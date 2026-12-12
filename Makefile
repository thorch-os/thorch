SHELL := /usr/bin/env bash

IMAGE ?= output/thorch-arch-aarch64.img
DEVICE ?=
THORCH_CONFIG ?= config/thorch.conf
ROCKNIX_REF ?= $(shell bash -c 'source "$(THORCH_CONFIG)" >/dev/null 2>&1; printf "%s" "$$ROCKNIX_REF"')
THORCH_SUDO_ENV := THORCH_USER,THORCH_PASSWORD,THORCH_ENABLE_SSH,THORCH_SOC,THORCH_IMAGE_SIZE,THORCH_IMAGE_AUTO_HEADROOM,THORCH_ROOT_FSTYPE,THORCH_BTRFS_MOUNT_OPTIONS,THORCH_USER_CACHE_TMPFS_SIZE,THORCH_BOOT_SIZE,THORCH_BOOT_LABEL,THORCH_ROOT_LABEL,THORCH_DEFAULT_SESSION,THORCH_IMAGE_PACKAGES,THORCH_BUILD_DIR,THORCH_ROOTFS_RUNNER,THORCH_OUTPUT_DIR,THORCH_LOCAL_REPO_DIR,THORCH_ROCKNIX_DIR,THORCH_KERNEL_OUT_DIR,THORCH_KERNEL_REPO,THORCH_KERNEL_REF,THORCH_KERNEL_TARBALL_URL,THORCH_KERNEL_TARBALL_SHA256,THORCH_KERNEL_CONFIG,THORCH_KERNEL_CONFIG_FRAGMENT,THORCH_KERNEL_PATCH_DIRS,THORCH_KERNEL_DTS_DIR,THORCH_KERNEL_DTS_PATCH_DIRS,THORCH_KERNEL_SOURCE_DIR,THORCH_KERNEL_BUILD_DIR,THORCH_KERNEL_CROSS_COMPILE,THORCH_KERNEL_JOBS,THORCH_PACKAGE_JOBS,FEX_NINJA_JOBS,ROCKNIX_REF,ROCKNIX_REPO,ALARM_ROOTFS_URL,ALARM_ROOTFS_SIG_URL,ALARM_ROOTFS_SHA256,ALARM_ROOTFS_SIGNING_KEYS,ALARM_ROOTFS_KEYRING_URL,ALARM_ROOTFS_KEYSERVER,ALARM_ROOTFS_KEY_FETCH_TIMEOUT,ALARM_MIRRORS,ALARM_MIRROR,THORCH_DISTCC,THORCH_DISTCC_PORT,THORCH_REPO_URL,THORCH_REPO_CHANNEL,THORCH_REPO_SIGLEVEL,THORCH_REPO_GPG_KEY,THORCH_REPO_PUBKEY,THORCH_REPO_RCLONE_REMOTE,THORCH_BASE_URL,THORCH_BASE_SNAPSHOT,THORCH_BASE_RCLONE_REMOTE
THORCH_SUDO := sudo --preserve-env=$(THORCH_SUDO_ENV)

comma := ,
THORCH_DOCKER_IMAGE ?= ghcr.io/thorch-os/thorch-build:latest
THORCH_DOCKER_ARM64_BASE_IMAGE ?= menci/archlinuxarm:base-devel@sha256:7dfa70d355b9f4daf754a528b9f140c122952efbd9b52742d22379391835151b
THORCH_DOCKER_BASE_IMAGE ?= $(shell if uname -m | grep -Eq '^(arm64|aarch64)$$'; then echo '$(THORCH_DOCKER_ARM64_BASE_IMAGE)'; else sed -n 's/^ARG THORCH_DOCKER_BASE_IMAGE=//p' Dockerfile; fi)
THORCH_DOCKER_CMD ?= $(shell if command -v docker >/dev/null 2>&1; then echo docker; elif command -v podman >/dev/null 2>&1; then echo podman; fi)
THORCH_DOCKER_WORKDIR ?= /work
THORCH_DOCKER_RUN_ARGS ?=
THORCH_DOCKER_INTERACTIVE ?= $(shell [ -t 0 ] && echo -it)
THORCH_DOCKER_ENV := $(subst $(comma), ,$(THORCH_SUDO_ENV))
THORCH_DOCKER_ENV_ARGS := $(foreach var,$(THORCH_DOCKER_ENV),--env $(var))
THORCH_DOCKER_FIX_OWNERSHIP ?= 1
HOST_UID ?= $(shell id -u)
HOST_GID ?= $(shell id -g)

# macOS bind mounts are normally case-insensitive, but the Arch rootfs contains
# case-distinct paths. Keep chroots and build caches on a native Docker volume;
# release artifacts still land in the repository's output directory.
ifeq ($(shell uname -s),Darwin)
THORCH_DOCKER_BUILD_DIR ?= /thorch-build
THORCH_DOCKER_BUILD_VOLUME ?= thorch-build-$(shell printf '%s' '$(CURDIR)' | cksum | awk '{print $$1}')
THORCH_DOCKER_BUILD_ARGS := --volume "$(THORCH_DOCKER_BUILD_VOLUME):$(THORCH_DOCKER_BUILD_DIR)" --env THORCH_BUILD_DIR="$(THORCH_DOCKER_BUILD_DIR)"
else
THORCH_DOCKER_BUILD_ARGS :=
endif

docker-audit docker-check docker-test docker-test-rust: THORCH_DOCKER_FIX_OWNERSHIP=0

.PHONY: help doctor ci audit sync kernel packages packages-userspace build fast nightly test test-rust check write clean docker-image-build docker-image-pull docker-shell publish-repo publish-repo-shared publish-repo-soc serve-repo snapshot-base

help:
	@printf '%s\n' \
	  'Thorch build targets:' \
	  '  make docker-image-build            Build the local Thorch Docker builder image' \
	  '  make docker-image-pull             Pull the Thorch Docker builder image' \
	  '  make docker-<target>               Run any make target inside the Docker builder' \
	  '  make docker-shell                  Open a shell inside the Docker builder' \
	  '  make doctor                        Diagnose the contributor environment' \
	  '  make ci                            Run the required rootless pull-request checks' \
	  '  make sync                         Sync ROCKNIX SM8550 patch and config sources' \
	  '  make kernel                       Sync ROCKNIX patches and build Linux 7.3.5 Thor kernel' \
	  '  make packages                     Build all local packages' \
	  '  make packages-userspace           Build local packages except linux-thorch' \
	  '  make build                        Build output/thorch-arch-aarch64.img' \
	  '  make fast                         Fast rebuild after one full build' \
	  '  make nightly                      Run audit, tests, build, and image check' \
	  '  make test                         Run local test suites' \
	  '  make test-rust                    Run Rust component unit tests' \
	  '  make check [IMAGE=...]            Validate a raw image or block device' \
	  '  make write DEVICE=/dev/sdX        Write IMAGE to removable media' \
	  '  make publish-repo                 Sign and publish all scopes to R2' \
	  '  make publish-repo-shared          Sign and publish [thorch-shared] to R2' \
	  '  make publish-repo-soc             Sign and publish [thorch-<soc>] to R2' \
	  '  make serve-repo                   Serve local packages on HTTP :8000 for LAN testing' \
	  '  make snapshot-base                Harvest and publish a frozen [thorch-base] snapshot' \
	  '  make audit                        Run release/source checks' \
	  '  make clean                        Remove generated build/output artifacts'

define thorch_docker_run
	@test -n "$(THORCH_DOCKER_CMD)" || { echo 'docker or podman is required'; exit 2; }
	$(THORCH_DOCKER_CMD) run --privileged --rm $(THORCH_DOCKER_INTERACTIVE) \
	  --security-opt label=disable \
	  $(THORCH_DOCKER_ENV_ARGS) \
	  --env HOST_UID="$(HOST_UID)" \
	  --env HOST_GID="$(HOST_GID)" \
	  --volume "$(CURDIR):$(THORCH_DOCKER_WORKDIR)" \
	  $(THORCH_DOCKER_BUILD_ARGS) \
	  --workdir "$(THORCH_DOCKER_WORKDIR)" \
	  $(THORCH_DOCKER_RUN_ARGS) \
	  "$(THORCH_DOCKER_IMAGE)" \
	  bash -lc 'set -euo pipefail; git config --global --add safe.directory "$(THORCH_DOCKER_WORKDIR)" 2>/dev/null || true; status=0; $(1) || status=$$?; if [[ "$(THORCH_DOCKER_FIX_OWNERSHIP)" == 1 ]]; then ./scripts/fix-container-ownership.sh "$${HOST_UID}" "$${HOST_GID}"; fi; exit "$$status"'
endef

docker-image-build:
	@test -n "$(THORCH_DOCKER_CMD)" || { echo 'docker or podman is required'; exit 2; }
	$(THORCH_DOCKER_CMD) build --pull \
	  --build-arg THORCH_DOCKER_BASE_IMAGE="$(THORCH_DOCKER_BASE_IMAGE)" \
	  --tag "$(THORCH_DOCKER_IMAGE)" --file Dockerfile .

docker-image-pull:
	@test -n "$(THORCH_DOCKER_CMD)" || { echo 'docker or podman is required'; exit 2; }
	$(THORCH_DOCKER_CMD) pull "$(THORCH_DOCKER_IMAGE)"

docker-shell:
	$(call thorch_docker_run,bash)

docker-%:
	$(call thorch_docker_run,make $* IMAGE="$(IMAGE)" DEVICE="$(DEVICE)" ROCKNIX_REF="$(ROCKNIX_REF)")

doctor:
	./scripts/doctor.sh

ci:
	./scripts/ci.sh

audit:
	./scripts/audit-release.sh

sync:
	./scripts/sync-rocknix-sources.sh --ref "$(ROCKNIX_REF)"

kernel:
	./scripts/build-thorch-kernel.sh

packages:
	$(THORCH_SUDO) ./scripts/build-packages.sh

packages-userspace:
	$(THORCH_SUDO) ./scripts/build-packages.sh --skip-kernel

build:
	$(THORCH_SUDO) ./scripts/build-image.sh

fast:
	$(THORCH_SUDO) ./scripts/build-image-fast.sh

nightly: audit test build
	$(MAKE) check IMAGE="$${THORCH_OUTPUT_DIR:-output}/thorch-arch-aarch64.img"

test:
	@set -euo pipefail; \
	if [[ "$$(id -u)" -eq 0 ]] && command -v runuser >/dev/null 2>&1; then \
	  test_user="$${SUDO_USER:-nobody}"; \
	  [[ "$${test_user}" != "root" ]] || test_user="nobody"; \
	  test_home="$$(mktemp -d)"; \
	  trap 'rm -rf "$${test_home}"' EXIT; \
	  chown "$${test_user}" "$${test_home}"; \
	  chmod 0700 "$${test_home}"; \
	  for test in tests/*.bash; do \
	    printf '== %s ==\n' "$$test"; \
	    runuser -u "$${test_user}" -- env \
	      HOME="$${test_home}" \
	      XDG_RUNTIME_DIR="$${test_home}" \
	      THORCH_BUILD_DIR="$${test_home}/build" \
	      QT_QPA_PLATFORM=offscreen \
	      GIT_CONFIG_COUNT=1 \
	      GIT_CONFIG_KEY_0=safe.directory \
	      GIT_CONFIG_VALUE_0='*' \
	      bash "$$test"; \
	  done; \
	else \
	  for test in tests/*.bash; do \
	    printf '== %s ==\n' "$$test"; \
	    bash "$$test"; \
	  done; \
	fi

test-rust:
	./scripts/test-rust-components.sh

check:
	./scripts/check-thorch-image.sh "$(IMAGE)"

write:
	@test -n "$(DEVICE)" || { echo 'DEVICE is required, for example DEVICE=/dev/sdX'; exit 2; }
	./scripts/check-thorch-image.sh "$(IMAGE)"
	$(THORCH_SUDO) ./scripts/write-image.sh "$(IMAGE)" "$(DEVICE)"

publish-repo:
	./scripts/publish-repo.sh --scope all

publish-repo-shared:
	./scripts/publish-repo.sh --scope shared

publish-repo-soc:
	./scripts/publish-repo.sh --scope soc

serve-repo:
	./scripts/publish-repo.sh --scope all --serve --unsigned

snapshot-base:
	$(THORCH_SUDO) ./scripts/snapshot-base.sh

clean:
	sudo rm -rf build output
