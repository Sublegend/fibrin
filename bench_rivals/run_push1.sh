#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.blood/bin:$HOME/.nix-profile/bin:$PATH"

echo "=== 1. Blood @inline(always) Tuned vs C (clang -O3) ==="
BLOOD_CPU=native blood --db /tmp/vein-db build sim.bench_fast.main --release --opt 3 --lto thin -o /tmp/vein_blood_inline
clang -O3 -march=native bench_rivals/vein_bench.c -o /tmp/vein_c_native

echo -n "Blood @inline(always) runs(ms): "
for run in 1 2 3 4 5; do
  t0=$(date +%s%N); /tmp/vein_blood_inline > /dev/null; t1=$(date +%s%N)
  echo -n "$(( (t1 - t0) / 1000000 )) "
done
echo ""

echo -n "C (-O3 -march=native) runs(ms): "
for run in 1 2 3 4 5; do
  t0=$(date +%s%N); /tmp/vein_c_native > /dev/null; t1=$(date +%s%N)
  echo -n "$(( (t1 - t0) / 1000000 )) "
done
echo ""

echo "=== 2. Official ABBA Duel ==="
BLOOD_CPU=native blood --db /tmp/vein-db profile sim.bench_fast.main --against /tmp/vein_c_native --runs 6

echo "=== 3. 32-Core Parallel Vein (64,000,000 wire frames!) ==="
BLOOD_CPU=native blood --db /tmp/vein-db build sim.bench_par.main --release --opt 3 --lto thin -o /tmp/vein_blood_par
/tmp/vein_blood_par
/tmp/vein_blood_par
/tmp/vein_blood_par
