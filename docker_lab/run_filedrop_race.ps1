$ErrorActionPreference = "Stop"

# Note: Run ./docker_lab/build_lab.sh in Linux/WSL first to build fibrin-drop,
# fibrin-node, and bundle the glibc loader for the Docker image.

function Cleanup {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "SilentlyContinue"
    docker rm -f fibrin-fd-rx fibrin-fd-tx 2>&1 | Out-Null
    docker network rm fibrin-fd-net 2>&1 | Out-Null
    $ErrorActionPreference = $prev
}

try {
    Cleanup
    $labDir = (Resolve-Path docker_lab).Path
    docker build -q -t fibrin-lab:latest docker_lab | Out-Null
    docker network create --subnet=10.91.0.0/24 fibrin-fd-net | Out-Null

    Write-Output "=== Spinning up 2 Docker containers with Linux tc netem: delay 35ms, loss 15% (70ms RTT) ==="
    docker run -d --name fibrin-fd-rx --cap-add=NET_ADMIN --network fibrin-fd-net --ip 10.91.0.20 `
        -v "${labDir}:/lab:ro" fibrin-lab:latest sleep 240 | Out-Null
    docker run -d --name fibrin-fd-tx --cap-add=NET_ADMIN --network fibrin-fd-net --ip 10.91.0.10 `
        -v "${labDir}:/lab:ro" fibrin-lab:latest sleep 240 | Out-Null

    docker exec fibrin-fd-rx tc qdisc add dev eth0 root netem delay 35ms loss 15%
    docker exec fibrin-fd-tx tc qdisc add dev eth0 root netem delay 35ms loss 15%

    docker exec fibrin-fd-tx sh -c "dd if=/dev/urandom of=/tmp/payload.bin bs=1024 count=4096 status=none && sha256sum /tmp/payload.bin"

    Write-Output ""
    Write-Output "=================================================================="
    Write-Output "  CONTENDER 1: LINUX KERNEL CUBIC TCP (4 MB, 15% loss, 70ms RTT)"
    Write-Output "=================================================================="
    docker exec -d fibrin-fd-rx perl /lab/tcp_rx.pl
    Start-Sleep -Milliseconds 300
    $tcpStart = [System.Diagnostics.Stopwatch]::StartNew()
    docker exec fibrin-fd-tx perl /lab/tcp_tx.pl
    $tcpStart.Stop()
    Start-Sleep -Milliseconds 200
    $tcpMs = $tcpStart.ElapsedMilliseconds
    $tcpKbps = [math]::Round((4096 * 1000) / [math]::Max(1, $tcpMs), 1)
    Write-Output "[linux-tcp] DONE! 4 MB transferred in ${tcpMs} ms (${tcpKbps} KB/s, plaintext CUBIC TCP)"
    docker exec fibrin-fd-rx sha256sum /tmp/tcp_out.bin

    Write-Output ""
    Write-Output "=================================================================="
    Write-Output "  CONTENDER 2: FIBRIN fibrin-drop (4 MB, AES-256-GCM + GF(256))"
    Write-Output "=================================================================="
    docker exec -d fibrin-fd-rx sh -c "/fibrin/ld-linux-x86-64.so.2 --library-path /fibrin /lab/fibrin-drop recv 9300 7-cobalt-tiger /tmp/fibrin_out.bin > /tmp/fibrin_rx.log 2>&1"
    Start-Sleep -Milliseconds 300
    $fibStart = [System.Diagnostics.Stopwatch]::StartNew()
    docker exec fibrin-fd-tx /fibrin/ld-linux-x86-64.so.2 --library-path /fibrin /lab/fibrin-drop send 10.91.0.20:9300 7-cobalt-tiger /tmp/payload.bin 25
    $fibStart.Stop()
    $fibMs = $fibStart.ElapsedMilliseconds
    Start-Sleep -Milliseconds 300
    docker exec fibrin-fd-rx cat /tmp/fibrin_rx.log
    docker exec fibrin-fd-rx sha256sum /tmp/fibrin_out.bin
    $ratio = [math]::Round($tcpMs / [math]::Max(1, $fibMs), 2)
    Write-Output ""
    Write-Output "=== 4 MB LAB RESULT: fibrin-drop (${fibMs}ms, encrypted) vs Linux CUBIC TCP (${tcpMs}ms, plaintext) -> ${ratio}x ==="
}
finally {
    Cleanup
}
