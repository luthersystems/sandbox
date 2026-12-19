# Copyright © 2021 Luther Systems, Ltd. All right reserved.

PROJECT_REL_DIR=..
include ${PROJECT_REL_DIR}/common.mk

TESTS_DIR=${PROJECT_ABS_DIR}/tests

LOCAL_POSTMAN_ENVIRONMENT=Docker.postman_environment.json

MARTIN_ENV_OPTS=
MARTIN_BIND_SOURCE=${PROJECT_ABS_DIR}
MARTIN_BIND_DEST=/etc/postman
MARTIN_BIND=${MARTIN_BIND_SOURCE}:${MARTIN_BIND_DEST}

MARTIN_COMMON_OPTS=-v ${MARTIN_BIND} -w ${MARTIN_BIND_DEST}/tests ${MARTIN_ENV_OPTS} --entrypoint sh
RUN_MARTIN=${DOCKER_RUN} ${MARTIN_COMMON_OPTS} ${MARTIN_IMAGE}:${MARTIN_VERSION}
RUN_MARTIN_NETWORK=${DOCKER_RUN} ${MARTIN_COMMON_OPTS} --network byfn ${MARTIN_IMAGE}:${MARTIN_VERSION}

POSTMAN_JSON=e2e.postman_collection.json
POSTMAN_SOURCE_FILES=$(shell find . -name '*.postman_collection.json' -o -name '*.martin_collection.yaml' | grep -v '${POSTMAN_JSON}')

.PHONY: default
default: all

.PHONY: all
all:

.PHONY: clean
clean:
	${RM} -f ${POSTMAN_JSON}

.PHONY: build
all: build
build: ${POSTMAN_JSON}

.PHONY: test-docker
test-docker:
	${TESTS_DIR}/run-postman-collections-docker.sh ${LOCAL_POSTMAN_ENVIRONMENT}

# The tests against make k3d-up's network. The oracle is a Service in the
# cluster, which k3d-up forwards to the host's localhost:8080, so martin uses
# the host's network instead of byfn. On macOS that needs Docker Desktop's
# host networking (Settings, Resources, Network).
.PHONY: test-k3d
test-k3d:
	${DOCKER_RUN} ${MARTIN_COMMON_OPTS} --network host ${MARTIN_IMAGE}:${MARTIN_VERSION} \
		${MARTIN_BIND_DEST}/tests/run-postman-collections.sh K3d.postman_environment.json

${POSTMAN_JSON}: ${POSTMAN_SOURCE_FILES}
	cd ../ && ./tests/cat-postman-collections-docker.sh > tests/$@

.PHONY: martincmd
martincmd:
	@echo ${RUN_MARTIN}

