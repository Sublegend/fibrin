#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.blood/bin:$HOME/.nix-profile/bin:$PATH"

echo "=== 1. Build Blood Native (-O3, thin LTO) ==="
blood --db /tmp/vein-db build sim.bench.main --release --opt 3 --lto thin -o /tmp/vein_blood

echo "=== 2. Build C Rival (clang -O3 -march=x86-64-v3) ==="
clang -O3 -march=x86-64-v3 bench_rivals/vein_bench.c -o /tmp/vein_c

echo "=== 3. Binary sizes ==="
echo "blood_native_bytes=$(stat -c%s /tmp/vein_blood)"
echo "c_native_bytes=$(stat -c%s /tmp/vein_c)"
echo "blood_wasm_bytes=$(stat -c%s /tmp/vein_proto.wasm)"
echo "blood_wasm_gzip_bytes=$(gzip -c /tmp/vein_proto.wasm | wc -c)"

echo "=== 4. Verify identical stdout across all 5 runtimes ==="
echo -n "Blood Native : "; /tmp/vein_blood
echo -n "Blood Wasm   : "; node bench_rivals/run_wasm.mjs
echo -n "C (clang -O3): "; /tmp/vein_c
echo -n "Node.js (JS) : "; node bench_rivals/vein_bench.mjs
echo -n "Python 3     : "; python3 bench_rivals/vein_bench.py

echo "=== 5. Timing 5 runs each (median ms for 1,000,000 full 2-way packet round-trips = 2M wire frames) ==="
bench_cmd() {
  local name="$1"
  shift
  local times=()
  for run in 1 2 3 4 5; do
    local t0 t1 dt
    t0=$(date +%s%N)
    "$@" > /dev/null
    t1=$(date +%s%N)
    dt=$(( (t1 - t0) / 1000000 ))
    times+=("$dt")
  done
  printf "%-16s runs(ms): %s\n" "$name" "${times[*]}"
}

bench_cmd "Blood Native" /tmp/vein_blood
bench_cmd "C (clang -O3)" /tmp/vein_c
bench_cmd "Blood Wasm" node bench_rivals/run_wasm.mjs
bench_cmd "Node.js (JS)" node bench_rivals/vein_bench.mjs
echo -n "Python 3         runs(ms): "
t0=$(date +%s%N); python3 bench_rivals/vein_bench.py > /dev/null; t1=$(date +%s%N)
echo "$(( (t1 - t0) / 1000000 )) (1 run)"

echo "=== 6. Blood built-in interleaved profiler: Blood vs C ==="
blood --db /tmp/vein-db profile sim.bench.main --against /tmp/vein_c --runs 6
