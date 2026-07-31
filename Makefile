REPO     := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
HOOK_DIR ?= $(HOME)/.task/hooks
HOOK     := on-modify.tmux-window

.PHONY: install uninstall test lint

# Symlink rather than copy: edits and `git pull` take effect immediately, with
# no re-install step to forget. The trade-off is that moving or deleting this
# repo leaves a dangling hook, which makes every `task` command report an
# error -- run `make uninstall` first.
install:
	@mkdir -p $(HOOK_DIR)
	@chmod +x $(REPO)/hooks/$(HOOK)
	@ln -sfn $(REPO)/hooks/$(HOOK) $(HOOK_DIR)/$(HOOK)
	@echo "installed $(HOOK_DIR)/$(HOOK) -> $(REPO)/hooks/$(HOOK)"

uninstall:
	@rm -f $(HOOK_DIR)/$(HOOK)
	@echo "removed $(HOOK_DIR)/$(HOOK)"

test:
	@$(REPO)/tests/run_tests.sh

# shellcheck is not a hard dependency -- it is absent on plenty of machines,
# including the one this was developed on.
lint:
	@if command -v shellcheck >/dev/null 2>&1; then \
		shellcheck $(REPO)/taskwarrior.tmux $(REPO)/scripts/*.sh $(REPO)/tests/run_tests.sh; \
	else \
		echo "shellcheck not installed, skipping"; \
	fi
