#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

typedef struct {
    uint8_t sender;
    uint8_t tag;
    uint8_t aux;
    uint64_t field_a;
    uint64_t field_b;
} Packet;

typedef struct {
    uint8_t id;
    uint8_t mode; // 0=Relay, 1=Probing, 2=Direct
    uint8_t granted_caps;
    uint64_t next_seq;
    uint64_t acked_seq;
    uint64_t recv_expected;
    uint64_t direct_deliveries;
    uint64_t direct_misses;
} Peer;

static inline uint32_t checksum32(const uint8_t *data, size_t len) {
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < len; i++) {
        h = (h ^ (uint32_t)data[i]) * 16777619u;
    }
    return h;
}

static inline void write_u32_be(uint8_t *buf, size_t off, uint32_t v) {
    buf[off]     = (uint8_t)((v >> 24) & 0xFFu);
    buf[off + 1] = (uint8_t)((v >> 16) & 0xFFu);
    buf[off + 2] = (uint8_t)((v >> 8) & 0xFFu);
    buf[off + 3] = (uint8_t)(v & 0xFFu);
}

static inline void write_u64_be(uint8_t *buf, size_t off, uint64_t v) {
    write_u32_be(buf, off, (uint32_t)(v >> 32));
    write_u32_be(buf, off + 4, (uint32_t)(v & 0xFFFFFFFFu));
}

static inline uint32_t read_u32_be(const uint8_t *buf, size_t off) {
    return ((uint32_t)buf[off] << 24)
         | ((uint32_t)buf[off + 1] << 16)
         | ((uint32_t)buf[off + 2] << 8)
         | (uint32_t)buf[off + 3];
}

static inline uint64_t read_u64_be(const uint8_t *buf, size_t off) {
    return ((uint64_t)read_u32_be(buf, off) << 32) | (uint64_t)read_u32_be(buf, off + 4);
}

static inline void encode_packet_into(Packet pkt, uint8_t out[32]) {
    out[0] = 'V'; out[1] = 'E'; out[2] = 1; out[3] = pkt.sender;
    out[4] = pkt.tag; out[5] = pkt.aux; out[6] = 0; out[7] = 0;
    write_u64_be(out, 8, pkt.field_a);
    write_u64_be(out, 16, pkt.field_b);
    out[24] = 0; out[25] = 0; out[26] = 0; out[27] = 0;
    uint32_t csum = checksum32(out, 28);
    write_u32_be(out, 28, csum);
}

static inline bool decode_packet(const uint8_t raw[32], Packet *out) {
    if (raw[0] != 'V' || raw[1] != 'E' || raw[2] != 1) return false;
    uint32_t expected = checksum32(raw, 28);
    uint32_t got = read_u32_be(raw, 28);
    if (expected != got) return false;
    out->sender = raw[3];
    out->tag = raw[4];
    out->aux = raw[5];
    out->field_a = read_u64_be(raw, 8);
    out->field_b = read_u64_be(raw, 16);
    return out->tag <= 4;
}

int main(void) {
    const uint64_t iters = 1000000ULL;
    Peer a = { .id = 0, .mode = 2, .granted_caps = 3, .next_seq = 1, .acked_seq = 0, .recv_expected = 1, .direct_deliveries = 0, .direct_misses = 0 };
    Peer b = { .id = 1, .mode = 2, .granted_caps = 3, .next_seq = 1, .acked_seq = 0, .recv_expected = 1, .direct_deliveries = 0, .direct_misses = 0 };
    uint8_t wire[32];
    uint64_t acc = 0;

    for (uint64_t i = 0; i < iters; i++) {
        uint64_t seq = a.next_seq++;
        uint64_t payload = i * 2654435761ULL + 17ULL;
        Packet dp = { .sender = a.id, .tag = 0, .aux = 1, .field_a = seq, .field_b = payload };
        encode_packet_into(dp, wire);
        __asm__ volatile("" : "+m"(wire));
        Packet rx;
        if (decode_packet(wire, &rx) && rx.tag == 0) {
            uint8_t bit = (uint8_t)(1u << rx.aux);
            if ((b.granted_caps & bit) != 0 && rx.field_a == b.recv_expected) {
                b.recv_expected++;
                b.direct_deliveries++;
                Packet ap = { .sender = b.id, .tag = 1, .aux = 1, .field_a = rx.field_a, .field_b = 0 };
                encode_packet_into(ap, wire);
                __asm__ volatile("" : "+m"(wire));
                Packet rx_ack;
                if (decode_packet(wire, &rx_ack) && rx_ack.tag == 1) {
                    if (rx_ack.field_a > a.acked_seq && rx_ack.field_a < a.next_seq) {
                        a.acked_seq = rx_ack.field_a;
                    }
                    a.direct_misses = 0;
                    acc += a.acked_seq + b.direct_deliveries;
                }
            }
        }
    }
    printf("vein-bench: iters=%llu checksum=%llu\n", (unsigned long long)iters, (unsigned long long)acc);
    return 0;
}
