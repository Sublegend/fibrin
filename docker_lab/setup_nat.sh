#!/bin/sh
set -e
MODE="$1"
LAN_PREFIX="$2"

WAN=$(ip -o -4 addr show | awk '$4 ~ /^10\.88\.0\./ {print $2; exit}')
LAN=$(ip -o -4 addr show | awk -v p="$LAN_PREFIX" 'index($4, p) == 1 {print $2; exit}')
echo "[nat-$MODE] WAN=$WAN LAN=$LAN"

iptables -F
iptables -t nat -F
iptables -P FORWARD DROP
iptables -A FORWARD -i "$LAN" -o "$WAN" -j ACCEPT
iptables -A FORWARD -i "$WAN" -o "$LAN" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
# Drop unsolicited WAN packets destined to router's own IP (so no ICMP unreachable)
iptables -A INPUT -i "$WAN" -p udp -j DROP

if [ "$MODE" = "symmetric" ]; then
  iptables -t nat -A POSTROUTING -o "$WAN" -p udp -j MASQUERADE --random-fully --to-ports 55000-55199
elif [ "$MODE" = "easy-a" ]; then
  iptables -t nat -A POSTROUTING -o "$WAN" -p udp -j MASQUERADE --to-ports 40000
else
  iptables -t nat -A POSTROUTING -o "$WAN" -p udp -j MASQUERADE --to-ports 50000
fi
