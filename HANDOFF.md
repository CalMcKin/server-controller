# Minecraft Control Room — Handoff

Updated: 2026-12-23

## Current host deployment

- Repository: `/opt/server-controller`, branch `main`.
- K3s server node: `raspi-1`, single-node cluster, Kubernetes v1.37.4+k3s1.
- Docker Engine 29.1.3 builds images; K3s runs them with its bundled
  containerd.
- Both apps are in namespace `home-apps` and pinned to `raspi-1`:
  - `server-controller` at `http://<host-address>:8765/`
  - `portfolio-rebalancer` at `http://<host-address>:8000/`
- Rebuild and roll out both apps with
  `sudo /opt/server-controller/migrate-to-k3s.sh`. The script preserves
  `/opt/server-controller/.env`, imports the images into K3s, waits for both
  Deployments, checks the endpoints, then removes the former local systemd
  units.
- `paper-controller.service`, `portfolio-rebalancer.service`, and the stale
  local `paper.service` were removed. This host has no Paper server data.
- The controller remains configured in remote mode. Its ignored `.env`
  contains the remote API connection and secret; never commit or print it.
  The remote Paper service currently reports inactive.
- The controller pod runs as UID/GID 1000 and mounts only the `.env` file
  read/write so the Settings tab can save settings. The Docker build excludes
  `.env`.

Useful commands:

```sh
sudo k3s kubectl get nodes -o wide
sudo k3s kubectl -n home-apps get deployments,pods,services
sudo k3s kubectl -n home-apps logs deployment/server-controller
sudo /opt/server-controller/migrate-to-k3s.sh
```

The cluster currently has one primary node. Workloads have a node selector for
`raspi-1`; update placement and network assumptions when additional nodes are
added. The host has 3.7 GiB RAM, so running Paper locally may be memory-limited.

## Retained remote-host compatibility

`deploy.py`, `deploy/systemd/`, `deploy/paper-service.sh`,
`deploy/sudoers/paper-controller.in`, and `minecraft_agent.py` remain for the
separate Minecraft host's existing systemd/Paper and authenticated-agent
deployment. They are not used to run this host's Control Room. Do not remove
or migrate those remote-host components until the Minecraft host is
intentionally moved to Kubernetes.

The controller can save `SERVER_NAME`, `CONTROLLER_HOST`,
`MINECRAFT_JOIN_HOST`, `MINECRAFT_JOIN_PORT`, `GAME_AGENT_URL`, and
`SERVER_IMAGE` to `.env`. Changing the management URL requires the shared
game-agent token for confirmation. Keep the `.env` file writable by UID/GID
1000, but keep the project directory unwritable by the controller. Bind/port
changes require updating the K3s manifest and rolling out the controller pod;
changing `.env` alone does not reconfigure the host port. Legacy address/API
keys are automatically migrated when the application reads `.env`.

## Safety notes

- The Control Room has no login. Anyone who can reach it can inspect the
  console, change settings, and issue Minecraft console commands. Do not
  expose it directly to the public internet.
- The remote agent uses a bearer token and has no built-in TLS. Keep its port
  restricted to the controller host and use a trusted network/VPN or HTTPS
  proxy.
- Keep secrets in the ignored `.env`; do not include them in handoffs,
  manifests, logs, or commits.
