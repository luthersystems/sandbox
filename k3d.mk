# k3d.mk: the sandbox on a local k3d (k3s in Docker) cluster, made by the
# mars roles that make a deployed sandbox, instead of docker compose
# (k3d/README.md). `make up` keeps the compose network.
#
#   make k3d-up      cluster, Fabric network, phylum, gateway and oracle;
#                    the oracle is then on http://localhost:8080
#   make k3d-check   every peer on the channel, chaincode committed
#   make k3d-integration  the martin tests against the oracle
#   make k3d-down    delete the cluster
#
# The network scripts and playbooks (k3d.sh, fabric.yaml, phylum.yaml) come
# from the mars image this project pins (MARS_VERSION), so the local network
# runs the mars release a deployed sandbox runs. MARS_K3D_DIR=<mars
# checkout>/local/k3d uses a checkout instead, with its roles.

MARS_VERSION ?= v0.153.0
MARS_IMAGE ?= luthersystems/mars:${MARS_VERSION}
K3D_CLUSTER ?= sandbox
K3D_WORK ?= ${PROJECT_ABS_DIR}/build/k3d
MARS_K3D_DIR ?= ${PROJECT_ABS_DIR}/build/mars-k3d-${MARS_VERSION}
K3D_PHYLUM_VERSION_FILE = ${PROJECT_ABS_DIR}/build/k3d-phylum-version
K3D_ENV_FILE = k3d/inventories/k3d/group_vars/all/env.yaml

K3D_SH = K3D_CLUSTER=${K3D_CLUSTER} K3D_WORK=${K3D_WORK} \
	K3D_PROJECT=${PROJECT_ABS_DIR}/k3d MARS_IMAGE=${MARS_IMAGE} \
	${MARS_K3D_DIR}/k3d.sh

# A copy of local/k3d from the pinned image, one per version. It sits
# outside K3D_WORK, which k3d.sh's down command deletes.
${PROJECT_ABS_DIR}/build/mars-k3d-%/k3d.sh:
	mkdir -p $(dir $@)
	docker run --rm --entrypoint tar ${MARS_IMAGE} -C /opt/mars/local/k3d -c . | tar -x -C $(dir $@)

.PHONY: k3d-version-check
# The chaincode the network runs must be the substrate the phylum and the
# gateway are built for, as in the compose network.
k3d-version-check:
	@test "$$(sed -n 's/^substrate_chaincode_version: *//p' ${K3D_ENV_FILE})" = "${SUBSTRATE_VERSION}" || \
		{ echo "${K3D_ENV_FILE}: substrate_chaincode_version is not SUBSTRATE_VERSION (${SUBSTRATE_VERSION})" >&2; exit 1; }

.PHONY: k3d-up
k3d-up: k3d-version-check phylum portal-image ${MARS_K3D_DIR}/k3d.sh
	${K3D_SH} cluster
	k3d image import -c ${K3D_CLUSTER} sandbox/oracle:latest
	${K3D_SH} crypto
	${K3D_SH} fabric
	@# A new phylum version each time, as make up does, so the gateway and
	@# the oracle load the phylum just built.
	date +local-%s >${K3D_PHYLUM_VERSION_FILE}
	${K3D_SH} phylum "$(abspath phylum/$(shell ${MAKE} -s -C phylum phylum-path))" "$$(cat ${K3D_PHYLUM_VERSION_FILE})"
	K3D_PHYLUM_VERSION="$$(cat ${K3D_PHYLUM_VERSION_FILE})" ${K3D_SH} playbook app.yaml
	$(MAKE) k3d-port-forward

.PHONY: k3d-port-forward
# The oracle on localhost:8080, as the compose network publishes it. The
# forward runs in the background until k3d-down. nohup: CI runs make under
# `script`, whose pty sends SIGHUP to the background forward when make
# exits.
k3d-port-forward:
	-pkill -f "port-forward.*svc/umbrella-oracle"
	nohup ${K3D_SH} kubectl -n sandbox port-forward svc/umbrella-oracle 8080:80 \
		>${PROJECT_ABS_DIR}/build/k3d-port-forward.log 2>&1 &
	@echo "Oracle: http://localhost:8080 (log build/k3d-port-forward.log)"

.PHONY: k3d-check
k3d-check: ${MARS_K3D_DIR}/k3d.sh
	${K3D_SH} check

.PHONY: k3d-integration
k3d-integration:
	./scripts/wait-for-oracle.sh
	@cd tests && $(MAKE) test-k3d

.PHONY: k3d-down
k3d-down:
	-pkill -f "port-forward.*svc/umbrella-oracle"
	-test ! -x ${MARS_K3D_DIR}/k3d.sh || ${K3D_SH} down
