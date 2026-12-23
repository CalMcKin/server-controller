#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PORTFOLIO_DIR="$(cd -- "${ROOT}/../rebalancing-your-lazy-portfolio" && pwd)"
NAMESPACE="home-apps"
PORTFOLIO_IMAGE="local/rebalancing-your-lazy-portfolio:1"
CONTROLLER_IMAGE="local/server-controller:1"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run this migration as root, for example: sudo $0" >&2
  exit 1
fi

for command_name in docker k3s systemctl curl; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "Required command not found: $command_name" >&2
    exit 1
  fi
done

if [[ ! -f "${ROOT}/.env" ]]; then
  echo "Missing ${ROOT}/.env; configure it from .env.example before deployment." >&2
  exit 1
fi

if ! systemctl is-active --quiet k3s; then
  echo "The k3s service must be active before deploying." >&2
  exit 1
fi

temporary_dir="$(mktemp -d)"
portfolio_was_active=false
controller_was_active=false
rollback_enabled=false

cleanup() {
  rm -rf -- "$temporary_dir"
}

rollback() {
  local status=$?
  trap - ERR
  if [[ "$rollback_enabled" == true ]]; then
    echo "Deployment failed; removing the new workloads and restoring active systemd services." >&2
    k3s kubectl -n "$NAMESPACE" delete -f "${PORTFOLIO_DIR}/k8s/deployment.yaml" \
      --ignore-not-found --wait=true || echo "Could not remove the portfolio workload during rollback." >&2
    k3s kubectl -n "$NAMESPACE" delete -f "${ROOT}/k8s/deployment.yaml" \
      --ignore-not-found --wait=true || echo "Could not remove the controller workload during rollback." >&2
    if [[ "$controller_was_active" == true ]]; then
      systemctl start paper-controller.service || echo "Could not restart paper-controller.service." >&2
    fi
    if [[ "$portfolio_was_active" == true ]]; then
      systemctl start portfolio-rebalancer.service || echo "Could not restart portfolio-rebalancer.service." >&2
    fi
  fi
  exit "$status"
}

trap cleanup EXIT
trap rollback ERR

echo "Building application images..."
docker build --tag "$PORTFOLIO_IMAGE" "$PORTFOLIO_DIR"
docker build --tag "$CONTROLLER_IMAGE" "$ROOT"

echo "Importing images into the K3s container runtime..."
docker save --output "${temporary_dir}/portfolio.tar" "$PORTFOLIO_IMAGE"
k3s ctr images import "${temporary_dir}/portfolio.tar"
docker save --output "${temporary_dir}/controller.tar" "$CONTROLLER_IMAGE"
k3s ctr images import "${temporary_dir}/controller.tar"

k3s kubectl apply -f "${ROOT}/k8s/namespace.yaml"

rollback_enabled=true
portfolio_was_active=false
if systemctl is-active --quiet portfolio-rebalancer.service; then
  portfolio_was_active=true
  systemctl stop portfolio-rebalancer.service
fi

controller_was_active=false
if systemctl is-active --quiet paper-controller.service; then
  controller_was_active=true
  systemctl stop paper-controller.service
fi

k3s kubectl apply -f "${PORTFOLIO_DIR}/k8s/deployment.yaml"
k3s kubectl apply -f "${ROOT}/k8s/deployment.yaml"
k3s kubectl -n "$NAMESPACE" rollout restart \
  deployment/portfolio-rebalancer deployment/server-controller
k3s kubectl -n "$NAMESPACE" rollout status deployment/portfolio-rebalancer --timeout=180s
k3s kubectl -n "$NAMESPACE" rollout status deployment/server-controller --timeout=180s

curl --noproxy '*' --fail --silent --show-error --max-time 10 \
  http://127.0.0.1:8000/ >/dev/null
curl --noproxy '*' --fail --silent --show-error --max-time 10 \
  --header 'Host: 127.0.0.1:8765' http://127.0.0.1:8765/ >/dev/null

rollback_enabled=false

for unit in portfolio-rebalancer.service paper-controller.service paper.service; do
  fragment_path="$(systemctl show --property=FragmentPath --value "$unit")"
  if [[ "$fragment_path" == "/etc/systemd/system/${unit}" ]]; then
    systemctl disable --now "$unit"
    rm -- "/etc/systemd/system/${unit}"
  fi
done

if [[ -f /etc/sudoers.d/paper-controller ]]; then
  rm -- /etc/sudoers.d/paper-controller
fi
systemctl daemon-reload

echo "Kubernetes workloads are ready."
echo "Portfolio Rebalancer: http://<host-address>:8000/"
echo "Minecraft Control Room: http://<host-address>:8765/"
echo "The controller retains its existing remote Minecraft API configuration."
echo "Paper itself was not deployed: no Paper server files are present on this host."
