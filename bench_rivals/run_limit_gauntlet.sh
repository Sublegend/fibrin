#!/usr/bin/env bash
set -u
export PATH="$HOME/.blood/bin:$HOME/.nix-profile/bin:/run/current-system/sw/bin:/usr/bin:/bin"

echo "=== LIMIT 1: pkg/verify Spec.fold() Symmetry Compression ==="
blood --db /tmp/vein-db test -k limit1 --show-output

echo ""
echo "=== LIMIT 2: Real Linux io_uring (linear struct std.sys.Uring) ==="
blood --db /tmp/vein-db run node.uring_probe.main --release

echo ""
echo "=== LIMIT 3: OpenSSL 3.6.3 Native FFI Swap (crypto.openssl) ==="
rm -rf /tmp/ossl_probe /tmp/ossl-db
mkdir -p /tmp/ossl_probe/src
cat > /tmp/ossl_probe/package.blood <<'EOF'
Package {
    name: "ossl_probe"
    entry: "ossl_probe.main"
    caps: [.Stdio]
    deps: [
        Dep { name: "crypto", source: .Blood, caps: [] }
        Dep { name: "crypto.openssl", source: .Blood, caps: [], allow_ffi: true }
    ]
}
EOF
cat > /tmp/ossl_probe/src/main.blood <<'EOF'
namespace ossl_probe
pub fn main() -> () needs { std.sys.Stdio } fails { std.sys.IoError, crypto.Error } {
    let raw = [7u8; 32]
    let nonce = crypto.aes_gcm.Nonce.new([1u8; 12])
    let plain = [42u8; 1024]
    let aad = [0u8; 12]

    // Benchmark 10,000 x 1KB AES-256-GCM seals: Pure Blood Unaudited vs OpenSSL 3 AES-NI!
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
    provide { crypto.openssl.OpenSsl } {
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
(
  cd /tmp/ossl_probe
  blood pkg lock 2>&1 || true
  echo "--- Try default link ---"
  blood --db /tmp/ossl-db run ossl_probe.main --release 2>&1 || true
  echo "--- Try with LIBRARY_PATH to NixOS OpenSSL 3.6.3 ---"
  LIBRARY_PATH=/nix/store/39jzpf9ray7mxjnlmqbrxlyz0dsz0448-openssl-3.6.3/lib \
  LD_LIBRARY_PATH=/nix/store/39jzpf9ray7mxjnlmqbrxlyz0dsz0448-openssl-3.6.3/lib \
  blood --db /tmp/ossl-db run ossl_probe.main --release 2>&1 || true
)

echo ""
echo "=== LIMIT 4: 1,000-Case Coverage-Guided VM Fuzzer ==="
blood --db /tmp/vein-db test --engine vm --fuzz 1000 -k fuzz
