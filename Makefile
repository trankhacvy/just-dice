PORT ?= 8765
# The system compiler: a shell with another SDKROOT breaks the native test build.
HOST_ENV := CC=/usr/bin/clang SDKROOT=$$(xcrun --show-sdk-path)
SBF := cargo build-sbf --tools-version v1.54 --arch v3
LOG := build/check.log

.PHONY: build run test check devnet

build:
	cd web && npm run build

run:
	python3 -m http.server $(PORT) --bind 127.0.0.1 -d build/web

test:
	cd program && env $(HOST_ENV) cargo test --workspace
	cd program && env $(HOST_ENV) $(SBF)
	cd program/tests-svm && env $(HOST_ENV) cargo test

# Godot exits 0 on a script error, so the log is searched.
check: test
	@mkdir -p build
	@cd web && npm run build > ../$(LOG) 2>&1 || { tail -20 ../$(LOG); echo "check: build failed"; exit 1; }
	@if grep -E 'SCRIPT ERROR|Parse Error|Compile Error|✘' $(LOG); then echo "check: build has errors"; exit 1; fi
	@echo "check: passed"

devnet:
	cd web && node test/devnet.mjs bot && node test/devnet.mjs friend
