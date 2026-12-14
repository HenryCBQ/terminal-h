# Common entry points. Run `make help` to list them.
.DEFAULT_GOAL := help
SWIFT_SOURCES := Sources Tests

.PHONY: help engine build test lint format arch verify icon app dmg run bench install cert release clean

help: ## List available targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

engine: ## Build libghostty-vt and its shell integration into vendor/ (once per pinned version)
	./scripts/build-ghostty-vt.sh

build: ## Debug build of every module
	swift build
	@./scripts/clean.sh temp

test: ## Run the unit tests
	swift test
	@./scripts/clean.sh temp

lint: ## Check formatting without changing files
	swift format lint --strict -r $(SWIFT_SOURCES)

format: ## Format Swift sources in place
	swift format format -i -r $(SWIFT_SOURCES)

arch: ## Check module boundaries and the no-comments rule
	./scripts/check-architecture.sh

verify: lint arch build test ## Everything a change must pass before delivery

icon: ## Regenerate Resources/AppIcon.icns from scripts/make-icon.swift
	./scripts/make-icon.sh

app: ## Release build packaged as build/terminal-h.app
	./scripts/build-app.sh release
	@./scripts/clean.sh temp

dmg: app ## Release app packaged as build/terminal-h-<version>.dmg
	./scripts/make-dmg.sh

run: ## Debug build packaged and launched
	./scripts/build-app.sh debug
	@./scripts/clean.sh temp
	open build/terminal-h.app

bench: app ## Measure startup, idle and peak memory and a 25 MB cat on the release app
	./scripts/bench.sh

cert: ## Create the free self-signed signing certificate in the login keychain (install.sh does it too)
	./scripts/make-signing-cert.sh

install: ## Build and install into /Applications
	./install.sh

release: ## Verify, build and sign the DMG here, tag v<VERSION> and publish it on GitHub Releases
	./scripts/release.sh

clean: ## Remove .build/, build/, the engine build cache and temporary leftovers (keeps vendor/)
	./scripts/clean.sh all
