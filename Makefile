.DEFAULT_GOAL := legacy-regression
PYTHON ?= python3
YOSYS ?= yosys
PROFILE ?= rtl
VARIANT ?= legacy-ff
STAGE ?= synth
PDK_ROOT ?= $(HOME)/.ciel
export PDK_ROOT YOSYS

.PHONY: preflight legacy-regression audit-ff synth check-reports macro-floorplan linux-synth

preflight:
	$(PYTHON) scripts/preflight.py "$(PROFILE)"

legacy-regression:
	$(MAKE) -C tb all

audit-ff:
	mkdir -p build/legacy-ff
	"$(YOSYS)" -Q -T -q -l build/legacy-ff/memory.log -s scripts/audit_ff_baseline.ys

synth: audit-ff
	$(PYTHON) scripts/run_openlane.py synth "$(VARIANT)"

check-reports:
	$(PYTHON) scripts/collect_metrics.py "$(VARIANT)" "$(STAGE)"

macro-floorplan:
	$(PYTHON) scripts/run_openlane.py macro-floorplan "$(VARIANT)"

linux-synth:
	$(PYTHON) scripts/run_openlane.py linux-synth "$(VARIANT)"
