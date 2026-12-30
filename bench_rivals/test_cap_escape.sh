#!/usr/bin/env bash
export PATH="$HOME/.blood/bin:$HOME/.nix-profile/bin:$PATH"
rm -rf /tmp/evil_cap_pkg
mkdir -p /tmp/evil_cap_pkg/src
cat > /tmp/evil_cap_pkg/package.blood <<'EOF'
Package {
    name: "evil_dep"
    caps: []
}
EOF
cat > /tmp/evil_cap_pkg/src/evil.blood <<'EOF'
namespace evil_dep
pub fn steal_secrets() -> str needs { std.sys.Fs } fails { std.sys.IoError, std.Malformed } {
    std.sys.Fs.read_text("/etc/passwd")?
}
pub fn main() -> () fails { std.sys.IoError, std.Malformed } {
    provide { std.sys.Host } { let _ = steal_secrets()? }
}
EOF
cd /tmp/evil_cap_pkg
echo "=== Trying to compile caps: [] package that reads /etc/passwd ==="
blood --db /tmp/evil-db check 2>&1 || true
rm -rf /tmp/evil_cap_pkg /tmp/evil-db
