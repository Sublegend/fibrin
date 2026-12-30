FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends iptables iproute2 procps gawk && rm -rf /var/lib/apt/lists/*
WORKDIR /fibrin
COPY fibrin-node ld-linux-x86-64.so.2 libc.so.6 setup_nat.sh /fibrin/
RUN printf '#!/bin/sh\nexec /fibrin/ld-linux-x86-64.so.2 --library-path /fibrin /fibrin/fibrin-node "$@"\n' > /usr/local/bin/fibrin-node && chmod +x /usr/local/bin/fibrin-node /fibrin/fibrin-node /fibrin/ld-linux-x86-64.so.2 /fibrin/setup_nat.sh
