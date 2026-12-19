# k3d.mk: the sandbox on a local k3d (k3s in Docker) cluster, deployed by
# the mars roles and Helm charts that deploy a sandbox on EKS, so they can be
# debugged locally (k3d/README.md). `make up` and `make down` use it unless
# FABRIC_COMPOSE=true, which keeps the docker compose network for now.
#
#   make k3d-up      cluster, Fabric network, phylum, gateway and oracle;
#                    the oracle is then on http://localhost:8080
#   make k3d-upgrade a new phylum version on the running network, and the
#                    gateway and oracle moved to it (make upgrade)
#   make k3d-check   every peer on the channel, chaincode committed
#   make k3d-monitoring  Prometheus and Grafana (mars's monitoring.yaml);
#                    k3d-up runs it unless K3D_MONITORING=false. Grafana,
#                    with mars's dashboards, is then on http://localhost:3000
#   make gcx ARGS=... gcx, Grafana's CLI for agents, against that Grafana
#   make k3d-integration  the martin tests against the oracle
#   make k3d-down    delete the cluster
#
# fabric-network-builder's k3d/k3d.sh (release FNB_K3D_VERSION) makes the
# cluster and the crypto material and runs mars's plays from the mars image
# (MARS_VERSION), so the local network runs the mars release a deployed
# sandbox runs. FNB_K3D_DIR=<builder checkout>/k3d uses a checkout of the
# script, and MARS_DEV_ROOT=<mars checkout> a checkout of the roles.

FNB_K3D_VERSION ?= v0.1.3
MARS_VERSION ?= v0.154.0
MARS_IMAGE ?= luthersystems/mars:${MARS_VERSION}
FNB_IMAGE ?= ${NETWORK_BUILDER_IMAGE}:${FNB_K3D_VERSION}
K3D_CLUSTER ?= sandbox
K3D_WORK ?= ${PROJECT_ABS_DIR}/build/k3d
FNB_K3D_DIR ?= ${PROJECT_ABS_DIR}/build/fnb-k3d-${FNB_K3D_VERSION}
K3D_PHYLUM_VERSION_FILE = ${PROJECT_ABS_DIR}/build/k3d-phylum-version
K3D_MONITORING ?= true
K3D_MONITORING_ON = $(filter 1 true yes on,${K3D_MONITORING})
# gcx needs Grafana 12 or later; mars's monitoring.yaml installs 12.3.
GCX_IMAGE ?= ghcr.io/grafana/gcx:v1.12.0
GCX_CONFIG_FILE = ${PROJECT_ABS_DIR}/build/gcx/config.yaml
K3D_ENV_FILE = k3d/inventories/k3d/group_vars/all/env.yaml

K3D_SH = env K3D_CLUSTER=${K3D_CLUSTER} K3D_WORK=${K3D_WORK} \
	K3D_PROJECT=${PROJECT_ABS_DIR}/k3d MARS_IMAGE=${MARS_IMAGE} \
	FNB_IMAGE=${FNB_IMAGE} ${FNB_K3D_DIR}/k3d.sh

# The builder's k3d directory at the pinned release, one per version. It
# sits outside K3D_WORK, which k3d.sh's down command deletes.
${PROJECT_ABS_DIR}/build/fnb-k3d-%/k3d.sh:
	mkdir -p $(dir $@)
	curl -fsSL https://codeload.github.com/luthersystems/fabric-network-builder/tar.gz/$* | \
		tar -xz -C $(dir $@) --strip-components=2 fabric-network-builder-$(patsubst v%,%,$*)/k3d

.PHONY: k3d-version-check
# The chaincode the network runs must be the substrate the phylum and the
# gateway are built for, as in the compose network.
k3d-version-check:
	@test "$$(sed -n 's/^substrate_chaincode_version: *//p' ${K3D_ENV_FILE})" = "${SUBSTRATE_VERSION}" || \
		{ echo "${K3D_ENV_FILE}: substrate_chaincode_version is not SUBSTRATE_VERSION (${SUBSTRATE_VERSION})" >&2; exit 1; }

# Monitoring comes after the app, not between the network and the phylum:
# installed first, its start-up load on a small (4-CPU) machine left the
# first phylum install reporting DOWN until the next make upgrade.
.PHONY: k3d-up
k3d-up: k3d-version-check ${FNB_K3D_DIR}/k3d.sh
	${K3D_SH} cluster
	${K3D_SH} crypto
	${K3D_SH} fabric
	$(MAKE) k3d-upgrade
	$(if ${K3D_MONITORING_ON},$(MAKE) k3d-monitoring)

.PHONY: k3d-upgrade
# A new phylum version each time, as make up and make upgrade do with
# compose, so the gateway and the oracle load the phylum just built: the
# phylum by mars's phylum.yaml, then the gateway and oracle by the umbrella
# role (k3d/app.yaml) at that version.
k3d-upgrade: phylum portal-image ${FNB_K3D_DIR}/k3d.sh
	k3d image import -c ${K3D_CLUSTER} sandbox/oracle:latest
	date +local-%s >${K3D_PHYLUM_VERSION_FILE}
	${K3D_SH} phylum "$(abspath phylum/$(shell ${MAKE} -s -C phylum phylum-path))" "$$(cat ${K3D_PHYLUM_VERSION_FILE})"
	K3D_PHYLUM_VERSION="$$(cat ${K3D_PHYLUM_VERSION_FILE})" ${K3D_SH} playbook app.yaml
	$(MAKE) k3d-port-forward-oracle

# The oracle on localhost:8080 and Grafana on localhost:3000, as the compose
# network and its tracing stack publish them, in the background until
# k3d-down (scripts/k3d-port-forward.sh says why it waits and checks). Each
# has its own target: make upgrade moves the oracle and leaves Grafana alone.
.PHONY: k3d-port-forward-oracle
k3d-port-forward-oracle:
	./scripts/k3d-port-forward.sh oracle sandbox umbrella-oracle umbrella-oracle \
		8080:80 oracle ${K3D_SH} kubectl

.PHONY: k3d-port-forward-grafana
k3d-port-forward-grafana:
	./scripts/k3d-port-forward.sh grafana grafana grafana grafana \
		3000:80 grafana ${K3D_SH} kubectl

.PHONY: k3d-port-forward-stop
# By the pid files, not pkill -f: a pattern would also match the shell make
# runs this recipe in, whose command line holds the same text.
k3d-port-forward-stop:
	for f in ${PROJECT_ABS_DIR}/build/k3d-port-forward-*.pid; do \
		test ! -f "$$f" || kill "$$(cat "$$f")" 2>/dev/null || true; \
		rm -f "$$f"; \
	done

.PHONY: k3d-monitoring
# Prometheus and Grafana (k3d-up runs it, and it adds them to a network made
# with K3D_MONITORING=false).
k3d-monitoring: ${FNB_K3D_DIR}/k3d.sh
	${K3D_SH} monitoring
	$(MAKE) k3d-port-forward-grafana

# gcx runs as the caller's uid, which has no home in its image: HOME=/tmp
# gives it a writable place for its lock files.
# gcx reads its Grafana from GCX_CONFIG_FILE. The local Grafana's login is
# admin/admin (mars's local.yaml), and a container has no OS keychain, so
# the file keeps it in plaintext (GCX_KEYCHAIN=off), mode 0600 under build/.
# An agent with gcx on the host can use the same file:
#   GCX_CONFIG=build/gcx/config.yaml gcx metrics query 'up' -d prometheus
${GCX_CONFIG_FILE}:
	mkdir -p $(dir $@)
	docker run --rm --network host -u "$$(id -u):$$(id -g)" \
		-v $(dir $@):/gcx -e GCX_CONFIG=/gcx/config.yaml -e GCX_KEYCHAIN=off -e HOME=/tmp \
		-e GRAFANA_PASSWORD=admin ${GCX_IMAGE} \
		login local --server http://localhost:3000 --basic-auth --user admin --org-id 1 --yes

.PHONY: gcx
# For example: make gcx ARGS="metrics query 'ledger_blockchain_height' -d prometheus"
gcx: ${GCX_CONFIG_FILE}
	docker run --rm --network host -u "$$(id -u):$$(id -g)" \
		-v $(dir ${GCX_CONFIG_FILE}):/gcx:ro -e GCX_CONFIG=/gcx/config.yaml -e HOME=/tmp \
		${GCX_IMAGE} ${ARGS}

.PHONY: k3d-check
k3d-check: ${FNB_K3D_DIR}/k3d.sh
	${K3D_SH} check

.PHONY: k3d-integration
# The same as make integration while k3d runs.
k3d-integration:
	./scripts/wait-for-oracle.sh
	@cd tests && $(MAKE) test-k3d

.PHONY: k3d-down
# Without the script (make clean removes build/), delete the cluster by
# name, so a cluster is never left running behind a quiet success.
k3d-down:
	$(MAKE) k3d-port-forward-stop
	rm -rf $(dir ${GCX_CONFIG_FILE})
	if [ -x ${FNB_K3D_DIR}/k3d.sh ]; then \
		${K3D_SH} down; \
	elif command -v k3d >/dev/null && k3d cluster get ${K3D_CLUSTER} >/dev/null 2>&1; then \
		k3d cluster delete ${K3D_CLUSTER} && rm -rf ${K3D_WORK}; \
	fi
