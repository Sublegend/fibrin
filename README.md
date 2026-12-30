# Fibrin — Stress-Testing Blood with a Capability-Sandboxed, Adaptive-FEC P2P Protocol

**Fibrin** is an experimental P2P transport and encrypted file-transfer prototype built in [Blood](https://github.com/anomalyco/blood) (`v0.0.26`) to stress-test what the language can do across systems networking: compile-time capability sandboxing (`caps: []`), `linear` cryptographic keys and OS handles, model-based conformance testing, single-source native + WebAssembly compilation, real Linux `iptables` NAT hole-punching, and adaptive GF(256) forward error correction tested over both simulated 15%-loss WANs and a real 5G cellular link.

> **Disclaimer:** This is an experimental language/protocol prototype, **not** production software. It uses Blood's `crypto.Unaudited` pure-Blood primitives, lacks a PAKE/Noise key-exchange handshake (passphrase PBKDF2 is used directly), buffers files in RAM, and uses a fixed token-bucket pacer rather than a TCP/BBR-fair congestion controller. Do not use it to protect sensitive production data.

---

## Why Blood Was Interesting for This

1. **Compile-Time Capability Sandboxing (`caps: []`)**
   The core protocol crate ([`proto/package.blood`](proto/package.blood)) declares `caps: []` — zero network, filesystem, clock, random, environment, or stdio access. All OS I/O and CSPRNG calls live strictly inside [`node/`](node/package.blood). The compiler statically guarantees that wire parsing, state transitions, AES-256-GCM framing, and GF(256) math cannot touch the OS.
2. **Linear Types for Secrets & OS Handles**
   `crypto.aes_gcm.Key`, `std.os.Fd`, and `std.sys.Uring` are `linear` types: Blood refuses to compile any branch or error path that forgets to wipe a key (`Key.wipe`) or close a socket/ring.
3. **Built-In Model Checking & Conformance Testing**
   Blood's `verify` library supports BFS reachability, temporal liveness, model-based conformance (`Sut`/`conform`) against the real `proto.Peer` implementation, and mutation gates directly inside `blood test`.
4. **One Core, Native LLVM + Small WebAssembly**
   The exact same `proto` package compiles to native x86-64 (`-O3`, thin LTO) and to small WebAssembly modules (`3,754 B` for the wire codec; `38,159 B` for full AES-256-GCM + GF(256)).

---

## Protocol & Security Design (`fibrin-drop`)

- **Per-Session CSPRNG Salt & Unique Nonces:** Every transfer draws a fresh 64-bit OS CSPRNG `session_salt` (`std.sys.Random.bytes(8)`), embeds it in the 20-byte `"FB"` shard header (bound as AES-GCM AAD), derives a unique per-session `linear` AES-256-GCM key via `PBKDF2-SHA256(passphrase, "fibrin-drop-v1:" || session_salt, 10000)`, and constructs a unique 96-bit nonce from `(session_salt[0..6], block_id, shard_idx, direction)`. Repeating a passphrase across transfers or directions never reuses a key or nonce.
- **Adaptive GF(256) Hybrid ARQ (Type-II Incremental Redundancy):**
  - Starts at **`4+0`** (zero FEC parity overhead on clean links, protecting only the last 4 tail blocks with `4+2` to avoid tail-loss timeouts).
  - **Bitmap Fast-Repair:** When the receiver's 20-byte sliding-window bitmap ACK (`"FW"`) shows 3+ newer blocks completed past an un-ACKed block, the sender waits ~40 ms and sends **only** the 2 GF(256) parity shards (`4` and `5`)—mathematically healing any 1–2 dropped data shards without resending the whole block.
  - Automatically steps proactive parity up (`4+0` → `4+1` → `4+2`) under sustained loss and back down when the link clears, with **zero receiver changes** (the receiver reconstructs any block as soon as any 4 of 6 authenticated shards arrive).
- **Honest File Integrity Check:** End-to-end file verification uses `std.crypto.sha256` (`file_sha256`), printed on both ends for verification.

---

## Verification, Testing & What Each Suite Actually Covers

To be exact about scope, the test suites fall into two distinct groups:

### Protocol & Implementation Tests
| Suite | What It Actually Verifies | Result |
|---|---|---|
| `proto/src/proto_tests.blood` | Wire codec round-trip, corruption rejection, `@budget(max_heap_allocs: 0)` on the hot-loop 32B codec + `Peer` step (`seal_file_shard` allocates a `Vec` per shard) | 4/4 pass, `--asan` clean, `blood lint proto` = 0 findings |
| `sim/src/model_tests.blood` | Abstract `Peer` Relay ↔ Direct hot-swap FSM (hand-written abstraction bounded to 2 messages / 3 generations: **75 states / 261 edges**), temporal liveness, model-based conformance testing (`Sut`/`conform`) against the real `proto.Peer`, and 2/2 mutation gates | All pass (does *not* formally prove `filedrop`, crypto, FEC, or NAT) |
| `sim/src/sim_tests.blood` | Deterministic NAT simulator VM fuzzing across randomized NAT timings | 1,000 / 1,000 cases pass |
| `sim/src/shield_tests.blood` | GF(256) 4+2 recovery property test (500 trials), AES-256-GCM tamper rejection + recovery, and per-session CSPRNG salt uniqueness / cross-session & direction replay rejection | 3/3 pass |

### Standalone Blood Model-Checker Stress Demos (Not Protocol Proofs)
| Suite | What It Tests | Result |
|---|---|---|
| `sim/src/limit_tests.blood` | Standalone 3-peer gossip toy exercising Blood's symmetry folding | 496 → 360 states |
| `sim/src/scale_tests.blood` | Standalone 4-counter state-space stress test (`Bounded` exploration, not a full proof) | 1,048,576 states explored in 924 ms |

---

## Benchmarks & Real-World Experiments

Measured on a 32-core desktop Linux/WSL2 host, Docker `iptables`/`tc netem` labs, and a real 5G cellular hotspot → remote low-power x86-64 Linux node over a WireGuard mesh.

### 1. Real-World 5G Cellular Test (Honest Headline Benchmark)
4 MB random encrypted file sent from a PC tethered to a **5G mobile hotspot** → a remote low-power Linux node over a WireGuard mesh (~61 ms RTT, ~0.2% natural loss). Note: this test ran the same adaptive-FEC v2 pacing loop prior to adding the 8-byte per-session salt header (+0.76% wire size).

| Contender | Time (4 MB) | Throughput | Notes |
|---|---|---|---|
| **Fibrin `filedrop` v1** (fixed `4+2` parity, 250 ms RTO) | 14,771 ms | 2.17 Mbps | Paid 50% FEC overhead on a clean link; 5G jitter tripped false timeouts |
| **Normal `scp`** (SSH/TCP — back-to-back run) | 4,881 ms | 6.56 Mbps | Standard encrypted TCP baseline |
| **Normal `scp`** (SSH/TCP — best observed run) | 3,449 ms | 9.28 Mbps | Best observed TCP baseline |
| **Fibrin `filedrop` v2** (Adaptive FEC `4+0..2` + Type-II IR) | **2,447 ms** (2,380 ms rx) | **13.7 Mbps** (14.1 Mbps rx) | **1.48×–2.09× faster than `scp`**, 0.19% FEC overhead, SHA-256 exact |

*Caveat:* Fibrin currently uses a rate-capped token-bucket pacer rather than a delay-based/BBR congestion controller, so it is not yet TCP-fair on heavily contested shared links.

### 2. Controlled 15%-Packet-Loss Docker Lab (FEC vs. Default CUBIC TCP)
Two Docker containers linked with `tc netem delay 35ms loss 15%` each way (70 ms RTT, 4 MB file, [`docker_lab/run_filedrop_race.ps1`](docker_lab/run_filedrop_race.ps1)):

| Contender | Encryption | Time (4 MB) | Throughput | Integrity |
|---|---|---|---|---|
| **Default Linux CUBIC TCP** (blocking Perl client) | Plaintext | 179,281 ms | 0.18 Mbps (22.8 KB/s) | SHA-256 exact |
| **Fibrin `filedrop`** (GF(256) `4+2`) | **AES-256-GCM** | **4,077 ms** | **8.2 Mbps** (458 math saves) | **SHA-256 exact** |

*Context:* Default loss-based CUBIC TCP is expected to collapse at 15% loss (per the Mathis formula). This lab illustrates why FEC-equipped UDP avoids loss-based TCP collapse on brutal links, rather than claiming a general 44× advantage over modern QUIC/BBR.

### 3. Controlled 5-Container Linux `iptables` NAT Hole-Punch Lab
Real Linux `netfilter` / `conntrack` routers with an artificial 80 ms `tc netem` WAN relay ([`docker_lab/run_nat_lab.sh`](docker_lab/run_nat_lab.sh)):
- **Easy NAT ↔ Easy NAT:** Relay → Direct upgrade succeeds with 0 dropped messages (dropping from the 80 ms artificial relay RTT to sub-millisecond in-container direct RTT).
- **Symmetric NAT Demo (`--random-fully --to-ports 55000-55199`):** Demonstrates Birthday-Paradox hole-punching mechanics with 28 spray sockets against a constrained 200-port ephemeral pool (~85% collision probability by construction; not a claim about general 65,535-port carrier CGNAT).

### 4. Compiler & Runtime Microbenchmarks
These measure Blood's LLVM/WASM codegen and kernel socket overhead, not end-to-end WAN throughput:
- **In-memory 32B codec + FSM microbenchmark (32 threads, `sim/src/bench_par.blood`):** 1.93B frames/sec (64M synthetic round-trips across 32 lanes). Single-threaded `-O3` thin-LTO matches an equivalent `clang -O3 -march=x86-64-v3` C implementation (`bench_rivals/vein_bench.c`).
- **WebAssembly (`wasm_mod`):** `3,754 B` raw (`1,882 B` gz) wire codec runs **6.13× faster** than equivalent JS in Chromium; `38,159 B` (`16,360 B` gz) runs full AES-256-GCM + GF(256) in-browser.
- **Local Linux UDP echo (`node/src/main.blood`):** 9 µs RTT / 212K pkts/s vs. Node.js `dgram` 35 µs RTT / 58K pkts/s.

---

## Real Blood `v0.0.26` Limits Encountered

- **`crypto.openssl` on NixOS:** External OpenSSL C-shim failed to link (`clang failed without a verifiable depfile`); pure-Blood `crypto.Unaudited` was used instead.
- **Static `musl` cross-linking:** `--target x86_64-unknown-linux-musl` requires an external musl sysroot not bundled with the toolchain.
- **Default CPU ISA (`x86-64-v3`):** Deploying binaries to older/low-power x86-64 machines without AVX2 triggers `Illegal instruction` unless built with `BLOOD_CPU=generic`.
- **`io_uring`:** Verified working on Linux 6.18 via `linear std.sys.Uring` (`node/src/uring_probe.blood`); `fibrin-drop` uses `std.sys.Poll` for portability.

---

## Repository Layout

```text
workspace.blood          # Blood workspace root (proto, sim, wasm_mod, node)
proto/                   # caps: [] pure core — wire codec, Peer FSM, GF(256) FEC, AES-256-GCM framing
sim/                     # Model-checking & conformance tests, NAT VM fuzz, FEC/crypto tests, microbenchmarks
wasm_mod/                # WebAssembly exports for the 3.7 KB wire codec and 38 KB AES-GCM+GF(256) module
node/                    # Linux UDP binaries: echo bench, NAT daemon, chaos race, io_uring probe, fibrin-drop CLI
docker_lab/              # build_lab.sh + reproducible iptables NAT & tc netem 15%-loss Docker lab scripts
bench_rivals/            # C, Node.js, Python, and WASM comparison runners
dashboard/               # Standalone interactive HTML dashboards from the test runs
```

---

## Reproducing Locally

Requires [Blood `v0.0.26`](https://github.com/anomalyco/blood) and `clang` + `lld` on Linux or WSL2.

### 1. Run Tests & Lint
```bash
blood --db /tmp/fibrin-db test proto
blood --db /tmp/fibrin-db test sim
blood --db /tmp/fibrin-db lint proto
```

### 2. Build & Run `fibrin-drop`
```bash
# Use BLOOD_CPU=generic when targeting older non-AVX2 x86-64 hosts
blood --db /tmp/fibrin-db build node.filedrop.main --release --opt 3 -o fibrin-drop

# Receiver:
./fibrin-drop recv 9300 my-passphrase /tmp/received.bin

# Sender (optional last arg = max pacing rate in Mbps, default 25):
./fibrin-drop send <RECEIVER_IP>:9300 my-passphrase /path/to/file.bin 20
```

### 3. Build & Run the Docker Labs
```bash
# 1. Build native binaries & bundle the host glibc loader/libc for Docker:
./docker_lab/build_lab.sh

# 2. Run the 5-container iptables NAT lab (Linux/macOS):
./docker_lab/run_nat_lab.sh
```
On Windows with WSL2 + Docker Desktop:
```powershell
wsl -- ./docker_lab/build_lab.sh
powershell -ExecutionPolicy Bypass -File .\docker_lab\run_nat_lab.ps1
powershell -ExecutionPolicy Bypass -File .\docker_lab\run_filedrop_race.ps1
```
