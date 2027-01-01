# Copyright © 2021 Luther Systems, Ltd. All right reserved.

# config.mk
#
# General project configuration that configures make targets and tracks
# dependency versions.

# PROJECT and VERSION are attached to docker images and phylum deployment
# artifacts created during the build process.
PROJECT=sandbox
VERSION=0.1.0-SNAPSHOT
SERVICE_DIR=portal

# The makefiles use docker images to build artifacts in this project.  These
# variables configure the images used for builds.
# https://github.com/luthersystems/buildenv
BUILDENV_TAG=v0.1.59
# The build-harden kit of the same buildenv release, pinned by digest.
# CI checks the built oracle image with this kit's policy, through the shared
# action luthersystems/.github/actions/harden-check. Bump it with BUILDENV_TAG.
HARDEN_KIT=luthersystems/build-harden:v0.1.59@sha256:3721ba34c0e66a4a36c01dd83d0fde0d48c26cec2155fa0cb4d11b944e799ed9

# These variables control the version numbers for parts of the Luther platform
# and should be kept up-to-date to leverage the latest platform features.
# See release notes: https://docs.luthersystems.com/luther/platform/release-notes
# Substrate stays on the latest v2 release: v3 changes the phylum API, so
# moving to it is a planned upgrade, not a version bump.
# From v2.266.1 on, substrate keeps connector requests in a private data
# collection of their own, connectorhub, so three versions move together:
# connectorhub v0.0.32 or later reads it, and fabric-network-builder v0.1.4 or
# later adds it to a new network. A network made by an older builder lacks it,
# and each connector request on it fails. To replace it, run make down,
# make -C fabric clean-generated and make up.
SUBSTRATE_VERSION=v2.266.1
CC_VERSION=${SUBSTRATE_VERSION}
CHAINCODE_VERSION=${CC_VERSION}
VERSION_SUBSTRATE=${CC_VERSION} # is this needed
SHIROCLIENT_VERSION=${SUBSTRATE_VERSION}
CONNECTORHUB_VERSION=v0.0.32
SHIROTESTER_VERSION=${SUBSTRATE_VERSION}
# https://github.com/luthersystems/fabric-network-builder
NETWORK_BUILDER_VERSION=v0.1.4
# https://hub.docker.com/r/luthersystems/martin (the e2e test runner)
MARTIN_VERSION=v1.3.0

# A golang module proxy server can greatly help speed up docker builds but the
# official proxy at https://proxy.golang.org only works for public modules.
# When your application needs private go module dependencies consider running a
# local athens-proxy server with an ssh/http configuration which can access
# private source repositories, otherwise set GOPRIVATE (or GONOPROXY and
# GONOSUMDB) if private modules are needed.  Though be aware that GOPRIVATE
# requires credentials (e.g. for github ssh) be available during builds which
# complicates things considerably.
# 		https://docs.gomods.io/
# 		https://golang.org/ref/mod#private-modules
GOPROXY ?= https://proxy.golang.org
GOPRIVATE ?=
GONOPROXY ?= ${GOPRIVATE}
GONOSUMDB ?= ${GOPRIVATE}

# These variables configure the Hyperledger Fabric image versions for running
# the full test network. They match the defaults of NETWORK_BUILDER_VERSION
# (its internal/cli/images.go). The Makefiles pass them to the builder as
# FNB_IMAGETAG, FNB_CAIMAGETAG and FNB_BASEIMAGETAG, so the images that make
# pulls are the ones the network runs, even when the two drift apart.
FABRIC_IMAGE_TAG=2.5.16
FABRIC_CA_IMAGE_TAG=1.5.21
BASE_IMAGE_TAG=0.4.22
