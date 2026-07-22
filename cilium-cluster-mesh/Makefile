SHELL := /usr/bin/env bash

CILIUM_VERSION ?= 1.16.5
APPS_PROFILE   ?= cil-apps
DB_PROFILE     ?= cil-db
DOCKER_NET     ?= cilium-poc
NET_SUBNET     ?= 192.168.101.0/24
NET_GATEWAY    ?= 192.168.101.1
APPS_STATIC_IP ?= 192.168.101.10
DB_STATIC_IP   ?= 192.168.101.20

export CILIUM_VERSION APPS_PROFILE DB_PROFILE DOCKER_NET NET_SUBNET NET_GATEWAY APPS_STATIC_IP DB_STATIC_IP

K_APPS := kubectl --context=$(APPS_PROFILE)
K_DB   := kubectl --context=$(DB_PROFILE)

.PHONY: help up network clusters cilium mesh workloads test bench status teardown

help:
	@echo "Cilium POC targets:"
	@echo "  make up        network, clusters, Cilium, mesh, MariaDB, global svc, client"
	@echo "  make test      assert mesh connected + cross-cluster query"
	@echo "  make bench     baseline vs mesh latency + delta"
	@echo "  make teardown  delete clusters and network"

up: network clusters cilium mesh workloads
	@echo ""
	@echo "==> POC is up. Run 'make test' then 'make bench'."

network:
	docker network inspect $(DOCKER_NET) >/dev/null 2>&1 || docker network create $(DOCKER_NET) --subnet=$(NET_SUBNET) --gateway=$(NET_GATEWAY)

clusters:
	minikube start -p $(APPS_PROFILE) --driver=docker --network=$(DOCKER_NET) --static-ip=$(APPS_STATIC_IP) --cni=false --service-cluster-ip-range=10.110.0.0/16
	minikube start -p $(DB_PROFILE) --driver=docker --network=$(DOCKER_NET) --static-ip=$(DB_STATIC_IP) --cni=false --service-cluster-ip-range=10.120.0.0/16

cilium:
	./scripts/install-cilium.sh

mesh:
	./scripts/connect-mesh.sh

workloads:
	$(K_DB) apply -f manifests/db/mariadb-customer-1.yaml
	$(K_DB) -n database-customer-1 rollout status deploy/mariadb --timeout=180s
	$(K_APPS) apply -f manifests/apps/mariadb-global-service.yaml
	$(K_APPS) apply -f manifests/apps/mysql-client-customer-1.yaml
	$(K_APPS) -n customer-apps-1 rollout status deploy/mysql-client --timeout=180s

test:
	@./scripts/test-mesh.sh

bench:
	@./scripts/bench.sh 50

status:
	-cilium clustermesh status --context=$(APPS_PROFILE)
	-$(K_APPS) -n customer-apps-1 logs deploy/mysql-client --tail=4

teardown:
	-minikube delete -p $(APPS_PROFILE)
	-minikube delete -p $(DB_PROFILE)
	-docker network rm $(DOCKER_NET)
	@echo "==> teardown complete"
