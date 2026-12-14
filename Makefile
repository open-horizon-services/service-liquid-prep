# Make targets for building the Liquid Prep Express service for Open Horizon.
#
# Adapted from the org-standard Makefiles in service-mqtt, service-fledge and
# service-homeassistant, adjusted to this repo's real layout:
#   - Express service and its Dockerfiles live in liquid-prep/liquid-prep-express/
#     (Dockerfile-amd64, Dockerfile-arm64; Dockerfile-arm is added by the
#     Dockerfile-fix PR for issue #3).
#   - The MMS sidecar Dockerfiles (Dockerfile-mms-<arch>) live at the repo root
#     and package liquid-prep/liquid-prep-express/mms-docker/.
#   - There is no horizon/ service definition in this repo yet, so `publish`
#     only prints what is missing instead of calling `hzn` blindly.

# Open Horizon organization namespace for publishing (override as needed).
export HZN_ORG_ID ?= examples

export SERVICE_NAME ?= service-liquid-prep
# Keep in sync with "version" in liquid-prep/liquid-prep-express/package.json.
export SERVICE_VERSION ?= 1.0.9

# Docker image naming used by the build:image:* scripts in
# liquid-prep/liquid-prep-express/package.json.
export DOCKER_IMAGE_BASE ?= playbox21/liquid-prep-express
export MMS_IMAGE_BASE ?= playbox21/mms-agent

EXPRESS_DIR := liquid-prep/liquid-prep-express
MMS_DIR := liquid-prep/liquid-prep-express/mms-docker

# Host port published by `make run` (container listens on 3000).
export PORT ?= 3003

# Default ARCH to this machine's architecture (assumes hzn CLI may be absent,
# so fall back to uname instead of requiring `hzn architecture`).
UNAME_M := $(shell uname -m)
ifeq ($(UNAME_M),x86_64)
export ARCH ?= amd64
else ifeq ($(UNAME_M),aarch64)
export ARCH ?= arm64
else ifeq ($(UNAME_M),arm64)
export ARCH ?= arm64
else
export ARCH ?= arm
endif

DOCKER_NAME := $(SERVICE_NAME)_$(ARCH)

default: help

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-18s %s\n", $$1, $$2}'

check: ## Display environment variables and tool availability
	@echo "====================="
	@echo "ENVIRONMENT VARIABLES"
	@echo "====================="
	@echo "HZN_ORG_ID        default: examples               actual: ${HZN_ORG_ID}"
	@echo "SERVICE_NAME      default: service-liquid-prep    actual: ${SERVICE_NAME}"
	@echo "SERVICE_VERSION   default: 1.0.9                  actual: ${SERVICE_VERSION}"
	@echo "DOCKER_IMAGE_BASE default: playbox21/liquid-prep-express actual: ${DOCKER_IMAGE_BASE}"
	@echo "MMS_IMAGE_BASE    default: playbox21/mms-agent    actual: ${MMS_IMAGE_BASE}"
	@echo "ARCH              default: $(UNAME_M)              actual: ${ARCH}"
	@echo "PORT              default: 3003                   actual: ${PORT}"
	@echo ""
	@echo "=================="
	@echo "TOOLS"
	@echo "=================="
	@command -v docker >/dev/null 2>&1 && echo "docker:  $$(docker --version)" || echo "docker:  NOT FOUND (required for build/run)"
	@command -v hzn >/dev/null 2>&1 && echo "hzn:     found" || echo "hzn:     NOT FOUND (only required for publish)"
	@command -v node >/dev/null 2>&1 && echo "node:    $$(node --version)" || echo "node:    NOT FOUND (required for test)"
	@echo ""

init: ## Verify local prerequisites for build/run/test
	@command -v docker >/dev/null || { echo "ERROR: docker is required (see Prerequisites in README.md)"; exit 1; }
	@command -v node >/dev/null || { echo "ERROR: node is required for the static test target"; exit 1; }
	@echo "Prerequisites OK. Run 'make build' to build the Express image for $(ARCH)."

build: ## Build the Express image for the current architecture
	docker build -t $(DOCKER_IMAGE_BASE)_$(ARCH):$(SERVICE_VERSION) -f $(EXPRESS_DIR)/Dockerfile.$(ARCH) $(EXPRESS_DIR)

build-all-arches: ## Build the Express image for amd64, arm and arm64
	ARCH=amd64 $(MAKE) build
	ARCH=arm $(MAKE) build
	ARCH=arm64 $(MAKE) build

build-mms: ## Build the MMS sidecar image for the current architecture
	docker build -t $(MMS_IMAGE_BASE)_$(ARCH):$(SERVICE_VERSION) -f Dockerfile-mms-$(ARCH) .

run: ## Run the Express container (publishes $(PORT) -> 3000)
	-docker rm -f $(DOCKER_NAME) 2> /dev/null || :
	docker run -d --name $(DOCKER_NAME) -p $(PORT):3000 -v mms_shared_volume:/mms_shared_volume $(DOCKER_IMAGE_BASE)_$(ARCH):$(SERVICE_VERSION)

stop: ## Stop and remove the Express container
	-docker rm -f $(DOCKER_NAME) 2> /dev/null || :

test: ## Static checks (plain-JS syntax + JSON validity; no unit harness is wired up in this repo)
	@for f in $(EXPRESS_DIR)/find-node.js $(EXPRESS_DIR)/index.js $(EXPRESS_DIR)/server.js $(MMS_DIR)/index.js $(MMS_DIR)/node-mon.js; do \
		echo "node --check $$f"; node --check $$f || exit 1; \
	done
	@for f in $(EXPRESS_DIR)/package.json $(MMS_DIR)/package.json $(MMS_DIR)/config/config.json liquid-prep/liquid-prep-app/package.json; do \
		echo "json.tool $$f"; python3 -m json.tool $$f > /dev/null || exit 1; \
	done
	@echo "Static checks passed. Note: liquid-prep-express/package.json has no test script"
	@echo "('echo Error: no test specified && exit 1') and the Angular Karma/Protractor"
	@echo "suites need node_modules plus a browser, so they are not run here."

clean: stop ## Remove the Express container and image for the current architecture
	-docker rmi $(DOCKER_IMAGE_BASE)_$(ARCH):$(SERVICE_VERSION) 2> /dev/null || :

clean-all-archs: ## Remove Express images for all architectures
	ARCH=amd64 $(MAKE) clean
	ARCH=arm $(MAKE) clean
	ARCH=arm64 $(MAKE) clean

publish: ## Publish to the Horizon Exchange (requires a horizon/ service definition, not yet in this repo)
	@if [ ! -f horizon/service.definition.json ]; then \
		echo "ERROR: horizon/service.definition.json does not exist in this repo yet."; \
		echo "This repo currently ships Dockerfiles only (see liquid-prep/README.md);"; \
		echo "add a horizon/ service definition before publishing. See issue #80."; \
		exit 1; \
	fi
	hzn exchange service publish -O -f horizon/service.definition.json

.PHONY: help check init build build-all-arches build-mms run stop test clean clean-all-archs publish
