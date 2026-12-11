# Kura — the checks CI runs, runnable before a push. `make check` is what
# .github/workflows/ci.yml runs (lint and test), so the two cannot differ.

SHELL := /bin/bash
LINT_FILES := packages/os-security/src/os-security packages/os-security/src/lib/*.sh \
	packages/os-config/src/os-config \
	packages/os-desktop/src/os-settings packages/os-desktop/src/os-settings-screens packages/os-desktop/src/os-apps packages/os-desktop/src/os-apps-files packages/os-desktop/src/os-desktop-cert packages/os-desktop/src/os-desktop-ca packages/os-desktop/src/os-proxy-conf \
	packages/os-desktop/src/os-kiosk packages/os-desktop/src/os-rdp-session packages/os-desktop/src/os-browser \
	scripts/common/*.sh scripts/common/kura-issue scripts/common/migrations/*.sh \
	scripts/packaging/*.sh scripts/release/*.sh scripts/catalog-smoke.sh scripts/catalog-smoke-https.sh scripts/catalog-check.sh \
	scripts/pc-installer/*.sh scripts/pc-installer/init scripts/pc-installer/udhcpc.script \
	scripts/rpi5/*.sh scripts/x86_64/*.sh tests/boot/*.sh

.PHONY: check lint test build clean proxy-check

check: lint test ## everything CI's lint and test jobs run

lint: ## shellcheck, with CI's own settings
	shellcheck --severity=warning $(LINT_FILES)

test: ## the shell tests
	bats tests/shell/*.bats

build: ## build every image (Debian or Ubuntu only)
	./build.sh build all

clean: ## remove build output
	./build.sh clean

proxy-check: ## the apps' HTTPS proxy with the real nginx and a stand-in app (needs nginx, python3, curl, openssl)
	./tests/boot/proxy-nginx.sh

catalog-check: ## the App Catalog's pinned images exist, for the PC and the Raspberry Pi (asks their registries; needs docker and a network)
	./scripts/catalog-check.sh

catalog-smoke: ## every App Catalog app installs, answers, updates and is removed on a real device: make catalog-smoke HOST=admin@device [APPS="jellyfin gitea"]
	@[ -n "$(HOST)" ] || { echo "make catalog-smoke HOST=<ssh-host>"; exit 2; }
	./scripts/catalog-smoke.sh "$(HOST)" $(APPS)
