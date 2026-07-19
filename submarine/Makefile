# Submariner cluster-mesh POC — Docker Desktop on macOS.
# See docs/runbook.md for the full explanation of each step.
# Run from this directory:  make up  ->  make test  ->  make teardown
#
# NOTE: macOS ships GNU Make 3.81 (no .ONESHELL), so each recipe line runs in
# its own shell. Multi-line logic (loops/conditionals) lives in scripts/.

SHELL := /usr/bin/env bash

# --- config (keep in sync with docs/runbook.md header) ---
APPS_PROFILE    ?= apps
DB_PROFILE      ?= db
DOCKER_NET      ?= submariner-poc
NET_SUBNET      ?= 192.168.100.0/24
NET_GATEWAY     ?= 192.168.100.1
APPS_STATIC_IP  ?= 192.168.100.10
DB_STATIC_IP    ?= 192.168.100.20
SUBMARINER_VERSION ?= 0.17.0

# Exported so scripts/*.sh inherit the same values.
export APPS_PROFILE DB_PROFILE DOCKER_NET NET_SUBNET NET_GATEWAY
export APPS_STATIC_IP DB_STATIC_IP SUBMARINER_VERSION

K_APPS := kubectl --context=$(APPS_PROFILE)
K_DB   := kubectl --context=$(DB_PROFILE)

.PHONY: help up network clusters mariadb mesh export clients test status teardown

help:
	@echo "Submariner POC targets:"
	@echo "  make up        Bring up everything (network, clusters, DB, mesh, exports, clients)"
	@echo "  make test      Assert mesh is connected and cross-cluster queries succeed"
	@echo "  make teardown  Delete both clusters, the docker network, and broker-info.subm"
	@echo ""
	@echo "  Sub-targets (run in order by 'up'): network clusters mariadb mesh export clients"
	@echo "  make status    Show mesh connections and client query logs"

up: network clusters mariadb mesh export clients
	@echo ""
	@echo "==> POC is up. Run 'make test' to verify."

network:
	@echo "==> [network] ensure $(DOCKER_NET) exists with an explicit subnet"
	docker network inspect $(DOCKER_NET) >/dev/null 2>&1 || docker network create $(DOCKER_NET) --subnet=$(NET_SUBNET) --gateway=$(NET_GATEWAY)

clusters:
	@echo "==> [clusters] start apps ($(APPS_STATIC_IP)) and db ($(DB_STATIC_IP))"
	minikube start -p $(APPS_PROFILE) --driver=docker --network=$(DOCKER_NET) --static-ip=$(APPS_STATIC_IP) --cni=calico --service-cluster-ip-range=10.110.0.0/16 --extra-config=kubeadm.pod-network-cidr=10.10.0.0/16
	minikube start -p $(DB_PROFILE) --driver=docker --network=$(DOCKER_NET) --static-ip=$(DB_STATIC_IP) --cni=calico --service-cluster-ip-range=10.120.0.0/16 --extra-config=kubeadm.pod-network-cidr=10.20.0.0/16
	@echo "==> [clusters] wait for Calico, then confirm pod CIDRs"
	$(K_APPS) -n kube-system wait --for=condition=Ready pod -l k8s-app=calico-kube-controllers --timeout=240s
	$(K_DB)   -n kube-system wait --for=condition=Ready pod -l k8s-app=calico-kube-controllers --timeout=240s
	test "$$($(K_APPS) get ippool default-ipv4-ippool -o jsonpath='{.spec.cidr}')" = "10.10.0.0/16"
	test "$$($(K_DB) get ippool default-ipv4-ippool -o jsonpath='{.spec.cidr}')" = "10.20.0.0/16"

mariadb:
	@echo "==> [mariadb] deploy both tenants on the db cluster"
	$(K_DB) apply -f manifests/db/mariadb-customer-1.yaml
	$(K_DB) apply -f manifests/db/mariadb-customer-2.yaml
	$(K_DB) -n database-customer-1 rollout status deploy/mariadb --timeout=180s
	$(K_DB) -n database-customer-2 rollout status deploy/mariadb --timeout=180s

mesh:
	@echo "==> [mesh] deploy broker + join both clusters (in-network subctl)"
	./scripts/deploy-mesh.sh
	@echo "==> [mesh] wait for gateways"
	$(K_DB)   -n submariner-operator wait --for=condition=Ready pod -l app=submariner-gateway --timeout=240s
	$(K_APPS) -n submariner-operator wait --for=condition=Ready pod -l app=submariner-gateway --timeout=240s

export:
	@echo "==> [export] export MariaDB services + create matching namespaces on apps"
	$(K_DB) apply -f manifests/submariner/service-exports.yaml
	$(K_APPS) create namespace database-customer-1 --dry-run=client -o yaml | $(K_APPS) apply -f -
	$(K_APPS) create namespace database-customer-2 --dry-run=client -o yaml | $(K_APPS) apply -f -

clients:
	@echo "==> [clients] deploy mysql-client apps"
	$(K_APPS) apply -f manifests/apps/mysql-client-customer-1.yaml
	$(K_APPS) apply -f manifests/apps/mysql-client-customer-2.yaml
	$(K_APPS) -n customer-apps-1 rollout status deploy/mysql-client --timeout=180s
	$(K_APPS) -n customer-apps-2 rollout status deploy/mysql-client --timeout=180s

test:
	@./scripts/test-mesh.sh

status:
	-docker exec $(DB_PROFILE) subctl show connections --kubeconfig /root/db.kubeconfig 2>/dev/null
	-$(K_APPS) -n customer-apps-1 logs deploy/mysql-client --tail=4
	-$(K_APPS) -n customer-apps-2 logs deploy/mysql-client --tail=4

teardown:
	@echo "==> [teardown] deleting clusters, network, broker-info"
	-minikube delete -p $(APPS_PROFILE)
	-minikube delete -p $(DB_PROFILE)
	-docker network rm $(DOCKER_NET)
	-rm -f broker-info.subm
	@echo "==> teardown complete"
