PORT ?= 8765
GODOT ?= godot
# On macOS the system compiler: a shell with another SDKROOT breaks the native test build.
ifeq ($(shell uname),Darwin)
HOST_ENV := CC=/usr/bin/clang SDKROOT=$$(xcrun --show-sdk-path)
else
HOST_ENV :=
endif
SBF := cargo build-sbf --tools-version v1.54 --arch v3
# Only this build takes the test validator. It never lands in target/deploy.
TEST_SO_DIR := target/test-deploy
# The delegation program devnet runs, for the svm tests. Not in git.
DELEGATION_ID := DELeGGvXpWV2fqJUhqcF5ZSYMS4JTLjteaAMARRSaeSh
DELEGATION_SO := program/tests-svm/fixtures/delegation.so
LOG := build/check.log

.PHONY: build run test check devnet

build:
	cd web && npm run build

run:
	python3 -m http.server $(PORT) --bind 127.0.0.1 -d build/web

test: $(DELEGATION_SO)
	cd program && env $(HOST_ENV) cargo test --workspace
# cargo-build-sbf keeps an output that looks newer, even another build's.
	rm -f program/target/deploy/dice_duel.so program/$(TEST_SO_DIR)/dice_duel.so
	cd program && env $(HOST_ENV) $(SBF) --features test-validator --sbf-out-dir $(TEST_SO_DIR)
	cd program && env $(HOST_ENV) $(SBF)
	cd program/tests-svm && env $(HOST_ENV) cargo test

# Godot exits 0 on a script error, so the log is searched.
check: test
	@mkdir -p build
	cd web && node test/matches.mjs && node test/wallet-app.mjs
	@cd web && npm run build > ../$(LOG) 2>&1 || { tail -20 ../$(LOG); echo "check: build failed"; exit 1; }
	@if grep -E 'SCRIPT ERROR|Parse Error|Compile Error|✘' $(LOG); then echo "check: build has errors"; exit 1; fi
# The export does not parse every script, so load them as the game does.
	@$(GODOT) --headless --path godot --quit > build/godot.log 2>&1; \
		if grep -E 'SCRIPT ERROR|Parse Error|Failed to load' build/godot.log; then echo "check: a script does not load"; exit 1; fi
	@echo "check: passed"

devnet:
	cd web && for scenario in friend cancel refuse strangers waiting absent held rematch rematch-race rematch-timeout; do node test/devnet.mjs $$scenario || exit 1; done

$(DELEGATION_SO):
	@mkdir -p $(dir $@)
	solana program dump -u https://rpc.magicblock.app/devnet $(DELEGATION_ID) $@
