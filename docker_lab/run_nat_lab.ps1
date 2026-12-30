$ErrorActionPreference = "Stop"

# Note: Run ./docker_lab/build_lab.sh in Linux/WSL first to build fibrin-node
# and bundle the glibc loader for the Docker image.

Write-Output "=== Building fibrin-lab Docker image (Blood binary + iptables + tc netem) ==="
docker build -q -t fibrin-lab:latest docker_lab
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

function Cleanup {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    docker rm -f fibrin-relay fibrin-nat-a fibrin-nat-b fibrin-peer-a fibrin-peer-b 2>&1 | Out-Null
    docker network rm fibrin-wan fibrin-lan-a fibrin-lan-b 2>&1 | Out-Null
    $ErrorActionPreference = $prev
}

try {
    Cleanup

    Write-Output "=== Creating 3 isolated Docker networks (WAN + LAN A + LAN B) ==="
    docker network create --subnet=10.88.0.0/24 fibrin-wan | Out-Null
    docker network create --subnet=10.88.1.0/24 fibrin-lan-a | Out-Null
    docker network create --subnet=10.88.2.0/24 fibrin-lan-b | Out-Null

    docker run -d --name fibrin-nat-a --cap-add=NET_ADMIN --sysctl net.ipv4.ip_forward=1 `
        --network fibrin-wan --ip 10.88.0.11 fibrin-lab:latest sleep 300 | Out-Null
    docker network connect --ip 10.88.1.2 fibrin-lan-a fibrin-nat-a

    docker run -d --name fibrin-nat-b --cap-add=NET_ADMIN --sysctl net.ipv4.ip_forward=1 `
        --network fibrin-wan --ip 10.88.0.12 fibrin-lab:latest sleep 300 | Out-Null
    docker network connect --ip 10.88.2.2 fibrin-lan-b fibrin-nat-b

    docker run -d --name fibrin-relay --cap-add=NET_ADMIN `
        --network fibrin-wan --ip 10.88.0.50 fibrin-lab:latest `
        sh -c "tc qdisc add dev eth0 root netem delay 40ms && exec fibrin-node relay 9000" | Out-Null

    docker run -d --name fibrin-peer-a --cap-add=NET_ADMIN `
        --network fibrin-lan-a --ip 10.88.1.10 fibrin-lab:latest sleep 300 | Out-Null
    docker exec fibrin-peer-a ip route replace default via 10.88.1.2

    docker run -d --name fibrin-peer-b --cap-add=NET_ADMIN `
        --network fibrin-lan-b --ip 10.88.2.10 fibrin-lab:latest sleep 300 | Out-Null
    docker exec fibrin-peer-b ip route replace default via 10.88.2.2

    docker exec fibrin-nat-a /fibrin/setup_nat.sh easy-a 10.88.1.

    Write-Output ""
    Write-Output "=================================================================="
    Write-Output "  TEST 1: LINUX KERNEL EASY NAT <-> EASY NAT (5 Containers)"
    Write-Output "=================================================================="
    docker exec fibrin-nat-b /fibrin/setup_nat.sh easy-b 10.88.2.

    docker exec -d fibrin-peer-b sh -c "fibrin-node peer-b 10.88.0.50:9000 easy > /tmp/peer_b_easy.log 2>&1"
    Start-Sleep -Milliseconds 500
    docker exec fibrin-peer-a fibrin-node peer-a 10.88.0.50:9000 easy
    Start-Sleep -Milliseconds 300
    docker exec fibrin-peer-b cat /tmp/peer_b_easy.log
    docker logs fibrin-relay
    docker exec fibrin-peer-b sh -c "pkill -f fibrin-node || true"

    Write-Output ""
    Write-Output "=================================================================="
    Write-Output "  TEST 2: SYMMETRIC NAT (200-port --random-fully pool, 28 probes)"
    Write-Output "=================================================================="
    docker rm -f fibrin-nat-b fibrin-relay | Out-Null
    docker run -d --name fibrin-nat-b --cap-add=NET_ADMIN --sysctl net.ipv4.ip_forward=1 `
        --network fibrin-wan --ip 10.88.0.12 fibrin-lab:latest sleep 300 | Out-Null
    docker network connect --ip 10.88.2.2 fibrin-lan-b fibrin-nat-b
    docker exec fibrin-nat-b /fibrin/setup_nat.sh symmetric 10.88.2.

    docker run -d --name fibrin-relay --cap-add=NET_ADMIN `
        --network fibrin-wan --ip 10.88.0.50 fibrin-lab:latest `
        sh -c "tc qdisc add dev eth0 root netem delay 40ms && exec fibrin-node relay 9000" | Out-Null
    Start-Sleep -Milliseconds 500

    docker exec -d fibrin-peer-b sh -c "fibrin-node peer-b 10.88.0.50:9000 symmetric > /tmp/peer_b_sym.log 2>&1"
    Start-Sleep -Milliseconds 500
    docker exec fibrin-peer-a fibrin-node peer-a 10.88.0.50:9000 symmetric
    Start-Sleep -Milliseconds 300
    docker exec fibrin-peer-b cat /tmp/peer_b_sym.log
    docker logs fibrin-relay
}
finally {
    Cleanup
}
