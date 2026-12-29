#!/usr/bin/env bash
set -euo pipefail

version="${1:?k3s version required}"
control=go-init-control
worker=go-init-worker

limactl shell "$control" bash -se -- "$version" <<'GUEST'
version="$1"
address=$(hostname -I | awk '{print $1}')
curl -fsSL https://get.k3s.io | sudo env INSTALL_K3S_VERSION="$version" sh -s - server \
  --node-name go-init-control --node-ip "$address" \
  --node-taint node-role.kubernetes.io/control-plane=true:NoSchedule \
  --disable traefik --disable servicelb --tls-san 127.0.0.1
GUEST

limactl shell "$control" sudo cat /var/lib/rancher/k3s/server/node-token |
  limactl shell "$worker" bash -c '
    set -euo pipefail
    read -r token
    address=$(hostname -I | awk "{print \$1}")
    curl -fsSL https://get.k3s.io | sudo env INSTALL_K3S_VERSION="$1" \
      K3S_URL=https://lima-go-init-control.internal:6443 K3S_TOKEN="$token" \
      sh -s - agent --node-name go-init-worker --node-ip "$address" \
      --node-label node-role.kubernetes.io/worker=true
  ' bash "$version"

limactl shell "$control" sudo k3s kubectl wait node --all --for=condition=Ready --timeout=5m
