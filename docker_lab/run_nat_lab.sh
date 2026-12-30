#!/usr/bin/env bash
set -euo pipefail

# Build Fibrin binaries and bundle the host's glibc loader + libc automatically
./docker_lab/build_lab.sh

echo "=== Building fibrin-lab Docker image (Blood binary + iptables + tc netem) ==="
docker build -q -t fibrin-lab:latest docker_lab

cleanup() {
  docker rm -f fibrin-relay fibrin-nat-a fibrin-nat-b fibrin-peer-a fibrin-peer-b >/dev/null 2>&1 || true
  docker network rm fibrin-wan fibrin-lan-a fibrin-lan-b >/dev/null 2>&1 || true
}
trap cleanup EXIT
cleanup

echo "=== Creating 3 isolated Docker networks (WAN + LAN A + LAN B) ==="
docker network create --subnet=10.88.0.0/24 fibrin-wan >/dev/null
docker network create --subnet=10.88.1.0/24 --internal fibrin-lan-a >/dev/null
docker network create --subnet=10.88.2.0/24 --internal fibrin-lan-b >/dev/null

docker run -d --name fibrin-nat-a --cap-add=NET_ADMIN --sysctl net.ipv4.ip_forward=1 \
  --network fibrin-wan --ip 10.88.0.11 fibrin-lab:latest sleep 300 >/dev/null
docker network connect --ip 10.88.1.2 fibrin-lan-a fibrin-nat-a

docker run -d --name fibrin-nat-b --cap-add=NET_ADMIN --sysctl net.ipv4.ip_forward=1 \
  --network fibrin-wan --ip 10.88.0.12 fibrin-lab:latest sleep 300 >/dev/null
docker network connect --ip 10.88.2.2 fibrin-lan-b fibrin-nat-b

docker run -d --name fibrin-relay --cap-add=NET_ADMIN \
  --network fibrin-wan --ip 10.88.0.50 fibrin-lab:latest \
  sh -c 'tc qdisc add dev eth0 root netem delay 40ms && exec fibrin-node relay 9000' >/dev/null

docker run -d --name fibrin-peer-a --cap-add=NET_ADMIN \
  --network fibrin-lan-a --ip 10.88.1.10 fibrin-lab:latest sleep 300 >/dev/null
docker exec fibrin-peer-a ip route replace default via 10.88.1.2

docker run -d --name fibrin-peer-b --cap-add=NET_ADMIN \
  --network fibrin-lan-b --ip 10.88.2.10 fibrin-lab:latest sleep 300 >/dev/null
docker exec fibrin-peer-b ip route replace default via 10.88.2.2

docker exec fibrin-nat-a /fibrin/setup_nat.sh easy-a 10.88.1.

echo ""
echo "=================================================================="
echo "  TEST 1: LINUX KERNEL EASY NAT <-> EASY NAT (5 Containers)"
echo "=================================================================="
docker exec fibrin-nat-b /fibrin/setup_nat.sh easy-b 10.88.2.

docker exec -d fibrin-peer-b sh -c 'fibrin-node peer-b 10.88.0.50:9000 easy > /tmp/peer_b_easy.log 2>&1'
sleep 0.4
docker exec fibrin-peer-a fibrin-node peer-a 10.88.0.50:9000 easy
sleep 0.3
echo "--- Peer B log ---"
docker exec fibrin-peer-b cat /tmp/peer_b_easy.log

echo ""
echo "=================================================================="
echo "  TEST 2: SYMMETRIC NAT (200-port --random-fully pool, 28 probes)"
echo "=================================================================="
docker rm -f fibrin-nat-b fibrin-relay >/dev/null
docker run -d --name fibrin-nat-b --cap-add=NET_ADMIN --sysctl net.ipv4.ip_forward=1 \
  --network fibrin-wan --ip 10.88.0.12 fibrin-lab:latest sleep 300 >/dev/null
docker network connect --ip 10.88.2.2 fibrin-lan-b fibrin-nat-b
docker exec fibrin-nat-b /fibrin/setup_nat.sh symmetric 10.88.2.

docker run -d --name fibrin-relay --cap-add=NET_ADMIN \
  --network fibrin-wan --ip 10.88.0.50 fibrin-lab:latest \
  sh -c 'tc qdisc add dev eth0 root netem delay 40ms && exec fibrin-node relay 9000' >/dev/null
sleep 0.4

docker exec -d fibrin-peer-b sh -c 'fibrin-node peer-b 10.88.0.50:9000 symmetric > /tmp/peer_b_sym.log 2>&1'
sleep 0.5
docker exec fibrin-peer-a fibrin-node peer-a 10.88.0.50:9000 symmetric
sleep 0.3
echo "--- Peer B log ---"
docker exec fibrin-peer-b cat /tmp/peer_b_sym.log
echo "--- Relay log ---"
docker logs fibrin-relay
