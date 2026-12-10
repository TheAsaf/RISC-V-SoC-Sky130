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
PHYSICAL_BUILD ?= build/phase6/macro-reg
COVERAGE_REPORT ?= build/phase5/coverage/coverage.json
export PDK_ROOT YOSYS

.PHONY: cdc-check bench dma-area preflight legacy-regression audit-ff synth check-reports macro-floorplan linux-synth firmware unit e2e baseline-collisions physical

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
	$(MAKE) -C firmware all APP=$(APP)

unit:
	@case "$(SUITE)" in uart|bus|sram|dma|cdc) ;; *) echo 'Supported SUITE is uart, bus, sram, dma or cdc' >&2; exit 1;; esac
	$(MAKE) -C tb unit-$(SUITE) MEM=$(MEM) PDK_ROOT="$(PDK_ROOT)"

e2e:
	@case "$(TEST)" in \
	  cold-boot-uart|uart-irq-context) $(MAKE) firmware APP=uart_smoke && \
	    $(MAKE) -C tb $(TEST) MEM=$(MEM) PDK_ROOT="$(PDK_ROOT)" ;; \
	  dma-all-modes) $(MAKE) firmware APP=dma_smoke && \
	    $(MAKE) -C tb $(TEST) MEM=$(MEM) PDK_ROOT="$(PDK_ROOT)" ROM=../build/firmware/dma_smoke/boot_rom.v ;; \
	  cdc-reset-dma) $(MAKE) firmware APP=cdc_reset && \
	    $(MAKE) -C tb $(TEST) MEM=$(MEM) PDK_ROOT="$(PDK_ROOT)" ROM=../build/firmware/cdc_reset/boot_rom.v ;; \
	  *) echo 'Unknown E2E test' >&2; exit 1 ;; \
	esac

bench:
	@test "$(SUITE)" = dma
	$(MAKE) firmware APP=dma_bench
	$(MAKE) -C tb dma-bench MEM=$(MEM) PDK_ROOT="$(PDK_ROOT)" ROM=../build/firmware/dma_bench/boot_rom.v

dma-area:
	$(MAKE) firmware APP=dma_bench
	$(PYTHON) scripts/dma_area.py "$(MEM)"

baseline-collisions:
	$(MAKE) -C tb baseline-collisions

cdc-check: firmware
	$(PYTHON) scripts/check_cdc_constraints.py "$(STAGE)" "$(VARIANT)"

.PHONY: gls
gls:
	@test "$(VARIANT)" = macro-reg || { echo 'GLS requires VARIANT=macro-reg' >&2; exit 1; }
	$(MAKE) firmware APP=gls_smoke
	@case "$(STAGE)" in \
	  rtl) ;; \
	  synth) $(PYTHON) scripts/phase5_route.py map gls_smoke ;; \
	  route) $(PYTHON) scripts/phase5_route.py route gls_smoke ;; \
	  *) echo 'GLS STAGE must be rtl, synth or route' >&2; exit 1 ;; \
	esac
	$(PYTHON) scripts/run_gls.py "$(STAGE)"

BUG ?= uart-rx-read-arrival

.PHONY: formal reproduce-bug
formal:
	$(PYTHON) scripts/verify_phase5.py formal $(if $(FORMAL_CASE),--case $(FORMAL_CASE))

reproduce-bug:
	@test "$(BUG)" = uart-rx-read-arrival
	$(PYTHON) scripts/verify_phase5.py replay

SEEDS ?= 8
.PHONY: coverage-check
coverage-check:
	$(PYTHON) scripts/collect_coverage.py --seeds "$(SEEDS)"

.PHONY: check-physical
check-physical:
	@test "$(VARIANT)" = macro-reg && test "$(PROFILE)" = release
	$(PYTHON) scripts/check_physical.py --build "$(PHYSICAL_BUILD)"

.PHONY: release-check
release-check:
	$(PYTHON) scripts/check_release.py "$(PHYSICAL_BUILD)" "$(COVERAGE_REPORT)"
	$(MAKE) lint formal reproduce-bug

.PHONY: lint
lint: firmware
	verilator --lint-only -Wall -Wno-fatal --top-module soc_top -GMEM_IMPL=1 \
		rtl/*.v rtl/bus/*.v rtl/cdc/*.v rtl/dma/*.v rtl/mem/*.v build/firmware/boot_rom.v
