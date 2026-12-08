.DEFAULT_GOAL := legacy-regression
PYTHON ?= python3
YOSYS ?= yosys
PROFILE ?= rtl
VARIANT ?= ff-comb
STAGE ?= synth
APP ?= uart_smoke
SUITE ?= uart
TEST ?= cold-boot-uart
MEM ?= ff-comb
PDK_ROOT ?= $(HOME)/.ciel
export PDK_ROOT YOSYS

.PHONY: preflight legacy-regression audit-ff synth check-reports macro-floorplan linux-synth firmware unit e2e baseline-collisions physical

preflight:
	$(PYTHON) scripts/preflight.py "$(PROFILE)"

legacy-regression: firmware
	$(MAKE) -C tb all

audit-ff:
	@echo 'For the historical legacy-ff audit, use the qualified Phase 1 commit.' >&2
	@exit 1

synth linux-synth: firmware
	$(PYTHON) scripts/phase2_physical.py "$(VARIANT)" synth

check-reports:
	$(PYTHON) -m json.tool "build/phase2/$(VARIANT)/metrics.json"

physical: firmware
	$(PYTHON) scripts/phase2_physical.py "$(VARIANT)" "$(STAGE)"

macro-floorplan:
	$(PYTHON) scripts/run_openlane.py macro-floorplan legacy-ff

firmware:
	@test "$(APP)" = uart_smoke || { echo 'Supported APP is uart_smoke' >&2; exit 1; }
	$(MAKE) -C firmware all

unit:
	@case "$(SUITE)" in uart|bus|sram) ;; *) echo 'Supported SUITE is uart, bus or sram' >&2; exit 1;; esac
	$(MAKE) -C tb unit-$(SUITE) MEM=$(MEM) PDK_ROOT="$(PDK_ROOT)"

e2e: firmware
	@case "$(TEST)" in cold-boot-uart|uart-irq-context) ;; *) echo 'Unknown E2E test' >&2; exit 1;; esac
	$(MAKE) -C tb $(TEST) MEM=$(MEM) PDK_ROOT="$(PDK_ROOT)"

baseline-collisions:
	$(MAKE) -C tb baseline-collisions
