#!/usr/bin/env bash
set -u
export PATH="$HOME/.blood/bin:$HOME/.nix-profile/bin:/run/current-system/sw/bin:/usr/bin:/bin"

OSSL_INC=$(ls -d /nix/store/*openssl*-dev/include 2>/dev/null | head -n 1 || true)
OSSL_LIB=$(ls -d /nix/store/*openssl*/lib 2>/dev/null | head -n 1 || true)
echo "OSSL_INC=${OSSL_INC:-MISSING}"
echo "OSSL_LIB=${OSSL_LIB:-MISSING}"

cat > /tmp/ossl_probe/src/main.blood <<'EOF'
namespace ossl_probe
pub fn main() -> () needs { std.sys.Stdio } fails { std.sys.IoError, crypto.Error } {
    let raw = [7u8; 32]
    let nonce = crypto.aes_gcm.Nonce.new([1u8; 12])
    let plain = [42u8; 1024]
    let aad = [0u8; 12]

    let t0 = std.perf.now_ns()
    provide { crypto.Unaudited } {
        let k = crypto.aes_gcm.Key.from_bytes(raw[0u64..32u64])?
        defer crypto.aes_gcm.Key.wipe(move k)
        for _ in 0u64..10000u64 {
            let _ = crypto.aes_gcm.Key.seal(k, nonce, aad[0u64..12u64], plain[0u64..1024u64])?
        }
    }
    let dt_pure_us = (std.perf.now_ns() - t0) / 1000u64

    let t1 = std.perf.now_ns()
    provide { crypto.openssl.Sys, crypto.openssl.Live } {
        let k = crypto.aes_gcm.Key.from_bytes(raw[0u64..32u64])?
        defer crypto.aes_gcm.Key.wipe(move k)
        for _ in 0u64..10000u64 {
            let _ = crypto.aes_gcm.Key.seal(k, nonce, aad[0u64..12u64], plain[0u64..1024u64])?
        }
    }
    let dt_ossl_us = (std.perf.now_ns() - t1) / 1000u64

    let s = "[crypto.openssl] LIVE SUCCESS! 10,000 x 1KB AES-256-GCM seals: Pure Blood=${dt_pure_us}us vs OpenSSL 3 AES-NI=${dt_ossl_us}us\n"
    let b = std.bytes.of_str(s)
    std.sys.Stdio.write_out(b.view_of())?
}
EOF

cd /tmp/ossl_probe
echo "=== Attempt 1: default NixOS env ==="
blood --db /tmp/ossl-db run ossl_probe.main --release 2>&1 || true

if [ -n "${OSSL_INC}" ] && [ -n "${OSSL_LIB}" ]; then
  echo "=== Attempt 2: with NixOS OpenSSL dev headers + lib ==="
  CPATH="$OSSL_INC" LIBRARY_PATH="$OSSL_LIB" LD_LIBRARY_PATH="$OSSL_LIB" \
  blood --db /tmp/ossl-db run ossl_probe.main --release 2>&1 || true
else
  echo "=== Attempt 2: trying nix shell nixpkgs#openssl.dev ==="
  nix shell nixpkgs#openssl.dev nixpkgs#openssl.out --command bash -c '
    export CPATH=$(ls -d /nix/store/*openssl*-dev/include | head -n 1)
    export LIBRARY_PATH=$(ls -d /nix/store/*openssl*/lib | head -n 1)
    export LD_LIBRARY_PATH="$LIBRARY_PATH"
    blood --db /tmp/ossl-db run ossl_probe.main --release
  ' 2>&1 || true
fi
