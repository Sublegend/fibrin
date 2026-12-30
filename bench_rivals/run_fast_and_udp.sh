#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.blood/bin:$HOME/.nix-profile/bin:$PATH"

echo "=== Build & Duel: Blood Tuned Fast-Path vs C (clang -O3) ==="
blood --db /tmp/vein-db build sim.bench_fast.main --release --opt 3 --lto thin -o /tmp/vein_blood_fast
echo -n "Blood Tuned: "; /tmp/vein_blood_fast
for run in 1 2 3 4 5; do
  t0=$(date +%s%N); /tmp/vein_blood_fast > /dev/null; t1=$(date +%s%N)
  echo -n "$(( (t1 - t0) / 1000000 )) "
done
echo "ms"
blood --db /tmp/vein-db profile sim.bench_fast.main --against /tmp/vein_c --runs 6

echo "=== Real Kernel UDP Race: Blood vs Node.js ==="
blood --db /tmp/vein-db run node.main --release
node bench_rivals/udp_node.mjs
