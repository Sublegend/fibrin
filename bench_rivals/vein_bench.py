import struct

ITERS = 1_000_000
HDR = struct.Struct(">BBBBBBHQQI")
CSUM = struct.Struct(">I")

def checksum32(data: memoryview) -> int:
    h = 2166136261
    for b in data:
        h = ((h ^ b) * 16777619) & 0xFFFFFFFF
    return h

wire = bytearray(32)
mv = memoryview(wire)
head = mv[:28]

def encode_into(sender: int, tag: int, aux: int, fa: int, fb: int) -> None:
    HDR.pack_into(wire, 0, 86, 69, 1, sender, tag, aux, 0, fa, fb, 0)
    CSUM.pack_into(wire, 28, checksum32(head))

def decode():
    if wire[0] != 86 or wire[1] != 69 or wire[2] != 1:
        return None
    if checksum32(head) != CSUM.unpack_from(wire, 28)[0]:
        return None
    _, _, _, sender, tag, aux, _, fa, fb, _ = HDR.unpack_from(wire, 0)
    return sender, tag, aux, fa, fb

next_seq = 1
acked_seq = 0
recv_expected = 1
direct_deliveries = 0
granted_caps = 3
acc = 0

for i in range(ITERS):
    seq = next_seq
    next_seq += 1
    payload = (i * 2654435761 + 17) & 0xFFFFFFFFFFFFFFFF
    encode_into(0, 0, 1, seq, payload)
    rx = decode()
    if rx and rx[1] == 0 and (granted_caps & (1 << rx[2])) and rx[3] == recv_expected:
        recv_expected += 1
        direct_deliveries += 1
        encode_into(1, 1, 1, rx[3], 0)
        ack = decode()
        if ack and ack[1] == 1 and acked_seq < ack[3] < next_seq:
            acked_seq = ack[3]
            acc += acked_seq + direct_deliveries

print(f"vein-bench: iters={ITERS} checksum={acc}")
