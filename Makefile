# Makefile — mermaid.nvim
#
# Authoritative documents: SPEC.md, AGENTS.md, docs/phase0-investigation.md,
# docs/phase0_MANUAL.md and docs/phase0_tmux_MANUAL.md. This file groups and
# delegates; it does not duplicate validation or wizard logic.

#==============================================================================#
#                                  CONFIG                                      #
#==============================================================================#

.DEFAULT_GOAL := help
MAKEFLAGS += --no-print-directory

MAX_LINE ?= 120
NVIM ?= nvim
PYTHON ?= python3
WIZARD ?=
ARGS ?=
export NVIM PYTHON

CODE_FILES := $(shell find lua prototypes scripts tests -type f \( -name '*.lua' -o -name '*.py' \) 2>/dev/null)
MENU := scripts/menu.py

ifneq ($(TERM),)
ifneq ($(shell command -v tput 2>/dev/null),)
B    := $(shell tput bold 2>/dev/null)
RED  := $(shell tput setaf 1 2>/dev/null)
GRN  := $(shell tput setaf 2 2>/dev/null)
YEL  := $(shell tput setaf 3 2>/dev/null)
BLU  := $(shell tput setaf 4 2>/dev/null)
MAG  := $(shell tput setaf 5 2>/dev/null)
CYA  := $(shell tput setaf 6 2>/dev/null)
D    := $(shell tput sgr0 2>/dev/null)
endif
endif

#==============================================================================#
#                                  RULES                                       #
#==============================================================================#

.PHONY: help fixtures test test-integration test-wizard test-tmux-wizard test-menu \
        typecheck format-check check verify wizards wizard tmux-wizard

##@ Help

help: ## Display this help page
	@awk 'BEGIN {FS = ":.*##"; \
			printf "\nUsage:\n  make $(GRN)<target>$(D)\n"} \
		/^[a-zA-Z_0-9-]+:.*?##/ { \
			printf "  $(GRN)%-18s$(D) %s\n", $$1, $$2 } \
		/^##@/ { \
			printf "\n%s\n", substr($$0, 5) }' $(MAKEFILE_LIST)

##@ Testing

fixtures: ## Generate deterministic PNG fixtures
	$(PYTHON) prototypes/phase0/png_fixture.py

test: fixtures ## Run headless API and plugin unit checks
	$(NVIM) --headless --clean -u NONE -c 'luafile prototypes/phase0/tests/headless_api_test.lua' -c 'qa!'
	$(NVIM) --headless --clean -u NONE -c 'luafile tests/run_unit.lua' -c 'qa!'

test-wizard: ## Check Phase 0 wizard catalog structure without launching Neovim
	PYTHONPATH=prototypes/phase0 $(PYTHON) -m unittest discover -s prototypes/phase0/tests -p 'test_phase0_wizard.py'

test-tmux-wizard: ## Check tmux wizard catalog structure without launching Neovim
	PYTHONPATH=prototypes/phase0 $(PYTHON) -m unittest discover -s prototypes/phase0/tests -p 'test_tmux_wizard.py'

test-integration: ## Run real mmdc async rendering checks
	$(NVIM) --headless --clean -u NONE -c 'luafile tests/run_integration.lua' -c 'qa!'

test-menu: ## Check wizard menu catalog integrity without launching anything
	PYTHONPATH=scripts $(PYTHON) -m unittest discover -s tests -p 'test_menu.py'

##@ Verification

typecheck: ## Run Lua static typecheck
	sh scripts/typecheck.sh

format-check: ## Check source line width
	$(PYTHON) scripts/check_width.py $(MAX_LINE) $(CODE_FILES)

check: test typecheck format-check ## Run full local gate
	@echo "$(GRN)check: OK$(D)"

verify: check test-integration ## Run local gate plus real renderer integration checks

##@ Interactive menus

wizards: ## Pick or launch WIZARD=<id> from the opt-in wizard catalog
	@$(PYTHON) $(MENU) --menu wizards $(if $(WIZARD),--select $(WIZARD),) -- $(ARGS)

# Hidden aliases: descriptions and commands live in scripts/menu.py CATALOG.
wizard tmux-wizard: ; @$(PYTHON) $(MENU) --menu wizards --select $@ -- $(ARGS)
