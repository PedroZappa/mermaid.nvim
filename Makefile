#==============================================================================#
#                                  MAKE CONFIG                                 #
#==============================================================================#

.DEFAULT_GOAL := check
MAKEFLAGS += --no-print-directory
SHELL := /bin/sh

MAX_LINE ?= 120

ifeq ($(NO_COLOR),)
ifneq ($(shell command -v tput 2>/dev/null),)
ifeq ($(shell test -t 1 && echo yes),yes)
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
endif

#==============================================================================#
#                                     PATHS                                    #
#==============================================================================#

CODE_FILES := $(shell find lua prototypes scripts -type f \( -name '*.lua' -o -name '*.py' \) 2>/dev/null)

#==============================================================================#
#                                    RULES                                     #
#==============================================================================#

##@ Validation

fixtures: ## Generate deterministic PNG fixtures
	python3 prototypes/phase0/png_fixture.py

test: fixtures ## Run headless vim.ui.img API checks
	nvim --headless --clean -u NONE -c 'luafile prototypes/phase0/tests/headless_api_test.lua' -c 'qa!'

typecheck: ## Run Lua static typecheck
	sh scripts/typecheck.sh

format-check: ## Check source line width
	python3 scripts/check_width.py $(MAX_LINE) $(CODE_FILES)

check: test typecheck format-check ## Run full local gate
	@echo "$(GRN)check: OK$(D)"

verify: check ## Alias for the full local gate

##@ Manual verification (opt-in, never in check or CI)

wizard: ## Run the interactive Phase 0 wizard
	python3 scripts/phase0_wizard.py --run

test-wizard: ## Check wizard catalog structure without launching Neovim
	PYTHONPATH=prototypes/phase0 python3 -m unittest discover -s prototypes/phase0/tests -p 'test_phase0_wizard.py'

tmux-wizard: ## Run the interactive tmux passthrough wizard
	python3 scripts/tmux_wizard.py --run

test-tmux-wizard: ## Check tmux wizard catalog structure without launching Neovim
	PYTHONPATH=prototypes/phase0 python3 -m unittest discover -s prototypes/phase0/tests -p 'test_tmux_wizard.py'

##@ Help

help: ## Display this help page
	@awk 'BEGIN {FS = ":.*##"; \
			printf "\nUsage:\n  make $(GRN)<target>$(D)\n"} \
		/^[a-zA-Z_0-9-]+:.*?##/ { \
			printf "  $(GRN)%-18s$(D) %s\n", $$1, $$2 } \
		/^##@/ { \
			printf "\n%s\n", substr($$0, 5) }' $(MAKEFILE_LIST)

.PHONY: fixtures test typecheck format-check check verify wizard test-wizard tmux-wizard test-tmux-wizard help
