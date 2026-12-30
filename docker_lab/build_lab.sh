#!/usr/bin/env bash
set -euo pipefail

# Build all Fibrin native Linux binaries and bundle the host's glibc loader + libc
# so docker_lab/Dockerfile works reproducibly on both NixOS and standard Linux distros.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DB_DIR="${FIBRIN_DB:-/tmp/fibrin-db}"

export PATH="$HOME/.blood/bin:$HOME/.nix-profile/bin:/run/current-system/sw/bin:$PATH"

cd "$ROOT_DIR"

echo "=== 1. Building Fibrin native binaries (--release --opt 3) ==="
blood --db "$DB_DIR" build node.daemon.main --release --opt 3 -o "$SCRIPT_DIR/fibrin-node"
blood --db "$DB_DIR" build node.filedrop.main --release --opt 3 -o "$SCRIPT_DIR/fibrin-drop"
blood --db "$DB_DIR" build node.shield_race.main --release --opt 3 -o "$SCRIPT_DIR/fibrin-shield"

echo "=== 2. Bundling dynamic loader & libc for container portability ==="
LOADER="$(ldd "$SCRIPT_DIR/fibrin-node" | awk '/ld-linux/ {print $1}')"
LIBC="$(ldd "$SCRIPT_DIR/fibrin-node" | awk '/libc\.so\.6/ {print $3}')"
cp -L "$LOADER" "$SCRIPT_DIR/ld-linux-x86-64.so.2"
cp -L "$LIBC" "$SCRIPT_DIR/libc.so.6"
chmod +x "$SCRIPT_DIR/fibrin-node" "$SCRIPT_DIR/fibrin-drop" "$SCRIPT_DIR/fibrin-shield" "$SCRIPT_DIR/ld-linux-x86-64.so.2"

echo "=== 3. Done! Run docker_lab/run_nat_lab.ps1 or docker_lab/run_filedrop_race.ps1 ==="
ls -lh "$SCRIPT_DIR/fibrin-node" "$SCRIPT_DIR/fibrin-drop" "$SCRIPT_DIR/fibrin-shield"
