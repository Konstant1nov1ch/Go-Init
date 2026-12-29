#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
credentials="${1:?pass a local directory for generated credentials}"

umask 077
mkdir -p "$credentials"

create_secret() {
  local namespace="$1" name="$2"
  shift 2
  if [[ -z $(kubectl -n "$namespace" get secret "$name" --ignore-not-found -o name) ]]; then
    kubectl -n "$namespace" create secret generic "$name" "$@"
  fi
}

create_namespace() {
  kubectl create namespace "$1" --dry-run=client -o yaml | kubectl apply -f -
}

password_file() {
  if [[ ! -s "$1" ]]; then
    openssl rand -hex 16 | tr -d '\n' > "$1"
  fi
}

create_namespace go-init
create_namespace monitoring

password_file "$credentials/postgres"
password_file "$credentials/minio"
password_file "$credentials/demo"
password_file "$credentials/grafana"
{ cat "$credentials/demo"; printf '\n'; } | htpasswd -nBi demo > "$credentials/htpasswd"

create_secret go-init go-init-postgres --from-file=POSTGRES_PASSWORD="$credentials/postgres"
create_secret go-init go-init-minio --from-literal=MINIO_ROOT_USER=go-init-storage \
  --from-file=MINIO_ROOT_PASSWORD="$credentials/minio"
create_secret go-init go-init-demo-auth --from-file=htpasswd="$credentials/htpasswd"
create_secret monitoring grafana-admin --from-literal=username=admin \
  --from-file=password="$credentials/grafana"

flux install --version=v2.10.2 --components=source-controller,kustomize-controller
kubectl apply -f "$root/flux/stand.yaml"

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --version 96.11.2 --namespace monitoring -f "$root/monitoring/values.yaml" --timeout 12m
kubectl apply -k "$root/monitoring"
