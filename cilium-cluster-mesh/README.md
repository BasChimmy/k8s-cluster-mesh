# Cilium Cluster Mesh POC

POC: connect an app in one Kubernetes cluster to MariaDB in another using
[Cilium Cluster Mesh](https://docs.cilium.io/en/stable/network/clustermesh/),
and measure the latency the mesh adds (a sibling Submariner POC exists on its own branch).

Run all commands from this directory.

## Quick start (Docker Desktop on macOS)

```bash
make up        # network, both clusters, Cilium, mesh, MariaDB, global svc, client
make test      # assert mesh is connected and the cross-cluster query works
make bench     # baseline vs mesh latency + delta
make teardown  # delete clusters, network
```

- Requirement: `prompt.txt`
- Design: `docs/superpowers/specs/2026-07-22-cilium-cluster-mesh-poc-design.md`
- Runbook (step-by-step): `docs/runbook.md`
