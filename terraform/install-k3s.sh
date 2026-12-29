#!/usr/bin/env bash
set -euo pipefail

version="${1:?k3s version required}"
control=go-init-control
worker=go-init-worker
download=$(mktemp -d)
trap 'rm -rf "$download"' EXIT

case "$(uname -m)" in
  arm64) suffix=-arm64; arch=arm64 ;;
  x86_64) suffix=; arch=amd64 ;;
  *) echo "Unsupported macOS architecture" >&2; exit 1 ;;
esac

release="https://github.com/k3s-io/k3s/releases/download/$version"
if [[ -n "${GO_INIT_K3S_ASSETS:-}" ]]; then
  cp "$GO_INIT_K3S_ASSETS/k3s$suffix" "$download/k3s$suffix"
  cp "$GO_INIT_K3S_ASSETS/sha256sum-$arch.txt" "$download/checksums"
  cp "$GO_INIT_K3S_ASSETS/install.sh" "$download/install.sh"
else
  curl -fsSL --retry 3 --max-time 180 "$release/k3s$suffix" -o "$download/k3s$suffix"
  curl -fsSL --retry 3 --max-time 60 "$release/sha256sum-$arch.txt" -o "$download/checksums"
  curl -fsSL --retry 3 --max-time 60 "https://raw.githubusercontent.com/k3s-io/k3s/$version/install.sh" -o "$download/install.sh"
fi
(
  cd "$download"
  awk -v file="k3s$suffix" '$2 == file { print }' checksums | shasum -a 256 -c
)

for vm in "$control" "$worker"; do
  limactl copy "$download/k3s$suffix" "$vm:/tmp/go-init-k3s"
  limactl copy "$download/install.sh" "$vm:/tmp/go-init-install-k3s.sh"
  limactl shell "$vm" sudo install -m 755 /tmp/go-init-k3s /usr/local/bin/k3s
  limactl shell "$vm" sudo install -D -m 644 /dev/stdin     /var/lib/rancher/k3s/agent/etc/kubelet.conf.d/20-go-init.conf <<'YAML'
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration
serializeImagePulls: false
maxParallelImagePulls: 6
YAML
done

limactl shell "$control" bash -se <<'GUEST'
address=$(hostname -I | awk '{print $1}')
sudo env INSTALL_K3S_SKIP_DOWNLOAD=true sh /tmp/go-init-install-k3s.sh server \
  --node-name go-init-control --node-ip "$address" \
  --node-taint node-role.kubernetes.io/control-plane=true:NoSchedule \
  --disable traefik --disable servicelb \
  --tls-san 127.0.0.1 --tls-san lima-go-init-control.internal
GUEST

limactl shell "$control" sudo cat /var/lib/rancher/k3s/server/node-token |
  limactl shell "$worker" sudo install -D -m 600 /dev/stdin /etc/rancher/k3s/go-init-token

limactl shell "$worker" sudo bash -se <<'GUEST'
address=$(hostname -I | awk '{print $1}')
env INSTALL_K3S_SKIP_DOWNLOAD=true K3S_URL=https://lima-go-init-control.internal:6443 \
  K3S_TOKEN_FILE=/etc/rancher/k3s/go-init-token \
  sh /tmp/go-init-install-k3s.sh agent --node-name go-init-worker --node-ip "$address"
GUEST

limactl shell "$control" sudo k3s kubectl wait node/go-init-control node/go-init-worker \
  --for=condition=Ready --timeout=5m
limactl shell "$control" sudo k3s kubectl label node go-init-worker \
  node-role.kubernetes.io/worker=true --overwrite
