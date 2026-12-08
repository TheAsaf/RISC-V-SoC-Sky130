.DEFAULT_GOAL := legacy-regression
PYTHON ?= python3
YOSYS ?= yosys
PROFILE ?= rtl
VARIANT ?= legacy-ff
STAGE ?= synth
APP ?= uart_smoke
SUITE ?= uart
TEST ?= cold-boot-uart
MEM ?= ff-comb
PDK_ROOT ?= $(HOME)/.ciel
export PDK_ROOT YOSYS

.PHONY: preflight legacy-regression audit-ff synth check-reports macro-floorplan linux-synth firmware unit e2e baseline-collisions

preflight:
	$(PYTHON) scripts/preflight.py "$(PROFILE)"

legacy-regression: firmware
	$(MAKE) -C tb all

audit-ff:
	mkdir -p build/legacy-ff
	"$(YOSYS)" -Q -T -q -l build/legacy-ff/memory.log -s scripts/audit_ff_baseline.ys

synth: firmware audit-ff
	$(PYTHON) scripts/run_openlane.py synth "$(VARIANT)"

check-reports:
	$(PYTHON) scripts/collect_metrics.py "$(VARIANT)" "$(STAGE)"

macro-floorplan:
	$(PYTHON) scripts/run_openlane.py macro-floorplan "$(VARIANT)"

linux-synth: firmware
	$(PYTHON) scripts/run_openlane.py linux-synth "$(VARIANT)"

firmware:
	@test "$(APP)" = uart_smoke || { echo 'Supported APP is uart_smoke' >&2; exit 1; }
	$(MAKE) -C firmware all

unit:
	@test "$(SUITE)" = uart || { echo 'Supported SUITE is uart' >&2; exit 1; }
	$(MAKE) -C tb unit

e2e: firmware
	@test "$(MEM)" = ff-comb || { echo 'Supported MEM is ff-comb' >&2; exit 1; }
	@case "$(TEST)" in cold-boot-uart|uart-irq-context) ;; *) echo 'Unknown E2E test' >&2; exit 1;; esac
	$(MAKE) -C tb $(TEST)

baseline-collisions:
	$(MAKE) -C tb baseline-collisions
