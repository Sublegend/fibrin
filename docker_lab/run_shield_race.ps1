$ErrorActionPreference = "Stop"

# Note: Run ./docker_lab/build_lab.sh in Linux/WSL first to build fibrin-shield
# and bundle the glibc loader for the Docker image.

function Cleanup {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    docker rm -f fibrin-shield-rx fibrin-shield-tx 2>&1 | Out-Null
    docker network rm fibrin-chaos-net 2>&1 | Out-Null
    $ErrorActionPreference = $prev
}

try {
    Cleanup
    $labDir = (Resolve-Path docker_lab).Path
    docker build -q -t fibrin-lab:latest docker_lab | Out-Null
    docker network create --subnet=10.90.0.0/24 fibrin-chaos-net | Out-Null

    Write-Output "=== Starting 2 Docker containers with Linux tc netem: delay 35ms, loss 22%, corrupt 3% ==="
    docker run -d --name fibrin-shield-rx --cap-add=NET_ADMIN --network fibrin-chaos-net --ip 10.90.0.20 `
        -v "${labDir}:/lab:ro" fibrin-lab:latest `
        sh -c "tc qdisc add dev eth0 root netem delay 35ms loss 22% corrupt 3% && exec /fibrin/ld-linux-x86-64.so.2 --library-path /fibrin /lab/fibrin-shield rx 9100" | Out-Null

    docker run -d --name fibrin-shield-tx --cap-add=NET_ADMIN --network fibrin-chaos-net --ip 10.90.0.10 `
        -v "${labDir}:/lab:ro" fibrin-lab:latest sleep 120 | Out-Null
    docker exec fibrin-shield-tx tc qdisc add dev eth0 root netem delay 35ms loss 22% corrupt 3%

    Start-Sleep -Milliseconds 400
    Write-Output "=== Running 3-Way Chaos Race (Raw UDP vs ARQ+AES-GCM vs Fibrin Shield GF(256)+AES-GCM) ==="
    docker exec fibrin-shield-tx /fibrin/ld-linux-x86-64.so.2 --library-path /fibrin /lab/fibrin-shield tx 10.90.0.20:9100
    Start-Sleep -Milliseconds 300
    Write-Output "=== Receiver Verified Log ==="
    docker logs fibrin-shield-rx
}
finally {
    Cleanup
}
