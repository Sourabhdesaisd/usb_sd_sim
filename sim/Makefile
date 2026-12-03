# USB 2.0 PHY UVM regression Makefile (Cadence Xcelium)
# Directed tests receive +USB_SPEED. Random tests deliberately omit it and
# select LS/FS/HS per packet from their own constrained-random sequences.

XRUN              ?= xrun
TOP               ?= top_tb
FILELIST          ?= filelist.f
TEST              ?= usb_phy_full_path_speed_test
USB_SPEED         ?= 1
SEED              ?= 1
RUN_INDEX         ?= 0
FAULT             ?= 1
RESET_CASE        ?= 0
UVM_VERBOSITY     ?= UVM_MEDIUM
EXTRA_ARGS        ?=
USB_SPEED_ARG     ?= +USB_SPEED=$(USB_SPEED)
RANDOM_MODE       ?= 0

TX_RANDOM_PACKETS       ?= 1500
RX_RANDOM_PACKETS       ?= 1500
RX_FAULT_ITERATIONS     ?= 60
CDR_RANDOM_ITERATIONS   ?= 90
EB_RANDOM_ITERATIONS    ?= 30
MIXED_ITERATIONS        ?= 90
RANDOM_RUNS             ?= 1

LOG_DIR           ?= logs
RANDOM_TAG        = $(if $(filter 1,$(RANDOM_MODE)),per_packet_speed,speed$(USB_SPEED))
LOG_FILE          = $(LOG_DIR)/$(TEST)_$(RANDOM_TAG)_seed$(SEED)_run$(RUN_INDEX).log
XRUN_FLAGS        = -64bit -uvm -sv -access +rwc
RUN_ARGS          = +UVM_TESTNAME=$(TEST) $(USB_SPEED_ARG) +USB_FAULT=$(FAULT) \
                    +RESET_CASE=$(RESET_CASE) +UVM_VERBOSITY=$(UVM_VERBOSITY) \
                    -seed $(SEED) $(EXTRA_ARGS)

.PHONY: all run run_random compile clean help ls fs hs directed_regression \
        ls_regression fs_regression hs_regression random_tx random_rx \
        random_fault random_cdr random_eb random_mixed random_regression \
        reset_regression fault_regression full_regression traceability_tests

all: run

# Directed, one configured speed.
run:
	@mkdir -p $(LOG_DIR)
	@echo "[USB_PHY] TEST=$(TEST) SPEED=$(USB_SPEED) SEED=$(SEED) LOG=$(LOG_FILE)"
	$(XRUN) $(XRUN_FLAGS) -f $(FILELIST) -top $(TOP) $(RUN_ARGS) -l $(LOG_FILE)

# Random, no speed plusarg. The UVM test randomizes every packet speed.
run_random:
	@mkdir -p $(LOG_DIR)
	@echo "[USB_PHY] TEST=$(TEST) SPEED=PER_PACKET_RANDOM SEED=$(SEED) LOG=$(LOG_FILE)"
	$(XRUN) $(XRUN_FLAGS) -f $(FILELIST) -top $(TOP) \
		+UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=$(UVM_VERBOSITY) \
		-seed $(SEED) $(EXTRA_ARGS) -l $(LOG_FILE)

ls:
	$(MAKE) run USB_SPEED=0
fs:
	$(MAKE) run USB_SPEED=1
hs:
	$(MAKE) run USB_SPEED=2

compile:
	@mkdir -p $(LOG_DIR)
	$(XRUN) $(XRUN_FLAGS) -f $(FILELIST) -top $(TOP) -elaborate -l $(LOG_DIR)/elaborate.log

# All 33 source-plan UVM classes are included here. PHY-15 is intentionally
# absent because it is absent from the actual Excel test plan.
PLAN_TESTS = \
 usb_phy_reset_clock_mode_test \
 usb_phy_tx_sie_protocol_test \
 usb_phy_tx_encoding_test \
 usb_phy_tx_eop_packet_test \
 usb_phy_cdr_lock_recovery_test \
 usb_phy_cdr_timing_stress_test \
 usb_phy_rx_valid_packet_test \
 usb_phy_rx_sync_guard_test \
 usb_phy_rx_eop_line_fault_test \
 usb_phy_rx_stuff_align_test \
 usb_phy_rx_bus_reset_test \
 usb_phy_rx_elastic_flow_test \
 usb_phy_rx_elastic_overflow_test \
 usb_phy_full_path_speed_test \
 usb_phy_tx_random_traffic_test \
 usb_phy_rx_random_packet_test \
 usb_phy_rx_random_fault_recovery_test \
 usb_phy_cdr_random_timing_test \
 usb_phy_elastic_random_stress_test \
 usb_phy_mixed_path_random_regression_test \
 usb_phy_hs_reset_chirp_gap_test \
 usb_phy_suspend_resume_gap_test \
 usb_phy_port_detect_gap_test \
 usb_phy_testmode_hub_gap_test \
 usb_phy_rx_encoding_error_test \
 usb_phy_rx_line_reset_error_test \
 usb_phy_rx_buffer_error_test \
 usb_phy_tx_data_rate_clk_test \
 usb_phy_tx_line_integrity_test \
 usb_phy_tx_inter_packet_gap_test \
 usb_phy_tx_max_length_test \
 usb_phy_tx_sie_contract_violation_test \
 usb_phy_tx_latency_phase_test

# All plan tests at one selected speed. Random-only classes are intentionally
# excluded and have dedicated run_random targets below.
DIRECTED_TESTS = $(filter-out usb_phy_tx_random_traffic_test usb_phy_rx_random_packet_test usb_phy_rx_random_fault_recovery_test usb_phy_cdr_random_timing_test usb_phy_elastic_random_stress_test usb_phy_mixed_path_random_regression_test,$(PLAN_TESTS))

directed_regression:
	@mkdir -p $(LOG_DIR); status=0; idx=1; \
	for t in $(DIRECTED_TESTS); do \
	  echo "[DIRECTED] $$t speed=$(USB_SPEED) run=$$idx"; \
	  $(MAKE) --no-print-directory run TEST=$$t USB_SPEED=$(USB_SPEED) SEED=$(SEED) RUN_INDEX=$$idx || status=1; \
	  idx=$$((idx+1)); \
	done; \
	exit $$status

ls_regression:
	$(MAKE) directed_regression USB_SPEED=0
fs_regression:
	$(MAKE) directed_regression USB_SPEED=1
hs_regression:
	$(MAKE) directed_regression USB_SPEED=2

# Exercise power-on, TX-interrupted and RX-interrupted reset cases.
reset_regression:
	@status=0; idx=1; \
	for speed in 0 1 2; do \
	  for reset_case in 1 2; do \
	    $(MAKE) --no-print-directory run TEST=usb_phy_reset_clock_mode_test \
	      USB_SPEED=$$speed RESET_CASE=$$reset_case SEED=$(SEED) RUN_INDEX=$$idx || status=1; \
	    idx=$$((idx+1)); \
	  done; \
	done; exit $$status

# Run every injected RX line/encoding/EOP fault mode at every speed. HS
# receive remains scored; absent HS CDR therefore produces genuine failures.
fault_regression:
	@status=0; idx=1; \
	for speed in 0 1 2; do \
	  for fault in 1 2 3 4; do \
	    for test in usb_phy_rx_eop_line_fault_test usb_phy_rx_line_reset_error_test; do \
	      $(MAKE) --no-print-directory run TEST=$$test USB_SPEED=$$speed FAULT=$$fault SEED=$(SEED) RUN_INDEX=$$idx || status=1; \
	      idx=$$((idx+1)); \
	    done; \
	  done; \
	done; exit $$status

# Random-speed regressions: all tests omit USB_SPEED and select a packet's
# speed internally. Seed is deterministic/replayable for each run.
random_tx:
	$(MAKE) --no-print-directory run_random TEST=usb_phy_tx_random_traffic_test \
		RANDOM_MODE=1 SEED=$(SEED) RUN_INDEX=$(RUN_INDEX) \
		EXTRA_ARGS="+TX_RANDOM_PACKETS=$(TX_RANDOM_PACKETS) $(EXTRA_ARGS)"

random_rx:
	$(MAKE) --no-print-directory run_random TEST=usb_phy_rx_random_packet_test \
		RANDOM_MODE=1 SEED=$(SEED) RUN_INDEX=$(RUN_INDEX) \
		EXTRA_ARGS="+RX_RANDOM_PACKETS=$(RX_RANDOM_PACKETS) $(EXTRA_ARGS)"

random_fault:
	$(MAKE) --no-print-directory run_random TEST=usb_phy_rx_random_fault_recovery_test \
		RANDOM_MODE=1 SEED=$(SEED) RUN_INDEX=$(RUN_INDEX) \
		EXTRA_ARGS="+RX_FAULT_ITERATIONS=$(RX_FAULT_ITERATIONS) $(EXTRA_ARGS)"

random_cdr:
	$(MAKE) --no-print-directory run_random TEST=usb_phy_cdr_random_timing_test \
		RANDOM_MODE=1 SEED=$(SEED) RUN_INDEX=$(RUN_INDEX) \
		EXTRA_ARGS="+CDR_RANDOM_ITERATIONS=$(CDR_RANDOM_ITERATIONS) $(EXTRA_ARGS)"

random_eb:
	$(MAKE) --no-print-directory run_random TEST=usb_phy_elastic_random_stress_test \
		RANDOM_MODE=1 SEED=$(SEED) RUN_INDEX=$(RUN_INDEX) \
		EXTRA_ARGS="+EB_RANDOM_ITERATIONS=$(EB_RANDOM_ITERATIONS) $(EXTRA_ARGS)"

random_mixed:
	$(MAKE) --no-print-directory run_random TEST=usb_phy_mixed_path_random_regression_test \
		RANDOM_MODE=1 SEED=$(SEED) RUN_INDEX=$(RUN_INDEX) \
		EXTRA_ARGS="+MIXED_ITERATIONS=$(MIXED_ITERATIONS) $(EXTRA_ARGS)"

random_regression:
	@status=0; idx=1; run=1; \
	while [ $$run -le $(RANDOM_RUNS) ]; do \
	  base_seed=$$(( $(SEED) + run - 1 )); \
	  echo "[RANDOM] run=$$run base_seed=$$base_seed"; \
	  $(MAKE) --no-print-directory random_tx SEED=$$((base_seed+0)) RUN_INDEX=$$idx || status=1; idx=$$((idx+1)); \
	  $(MAKE) --no-print-directory random_rx SEED=$$((base_seed+1)) RUN_INDEX=$$idx || status=1; idx=$$((idx+1)); \
	  $(MAKE) --no-print-directory random_fault SEED=$$((base_seed+2)) RUN_INDEX=$$idx || status=1; idx=$$((idx+1)); \
	  $(MAKE) --no-print-directory random_cdr SEED=$$((base_seed+3)) RUN_INDEX=$$idx || status=1; idx=$$((idx+1)); \
	  $(MAKE) --no-print-directory random_eb SEED=$$((base_seed+4)) RUN_INDEX=$$idx || status=1; idx=$$((idx+1)); \
	  $(MAKE) --no-print-directory random_mixed SEED=$$((base_seed+5)) RUN_INDEX=$$idx || status=1; idx=$$((idx+1)); \
	  run=$$((run+1)); \
	done; exit $$status

full_regression:
	@status=0; \
	$(MAKE) directed_regression USB_SPEED=0 SEED=$(SEED) || status=1; \
	$(MAKE) directed_regression USB_SPEED=1 SEED=$(SEED) || status=1; \
	$(MAKE) directed_regression USB_SPEED=2 SEED=$(SEED) || status=1; \
	$(MAKE) reset_regression SEED=$(SEED) || status=1; \
	$(MAKE) fault_regression SEED=$(SEED) || status=1; \
	$(MAKE) random_regression SEED=$(SEED) || status=1; \
	echo "USB_PHY_FULL_REGRESSION_STATUS=$$([ $$status -eq 0 ] && echo PASS || echo FAIL)"; \
	exit $$status

traceability_tests:
	@printf '%s\n' $(PLAN_TESTS)

clean:
	rm -rf xcelium.d INCA_libs xcelium_work *.history *.key *.diag
	rm -rf $(LOG_DIR)

help:
	@echo "Directed: make run TEST=usb_phy_tx_encoding_test USB_SPEED=1 SEED=10"
	@echo "Random TX: make random_tx SEED=12345"
	@echo "Random RX: make random_rx SEED=12345"
	@echo "Directed all-speed: make ls_regression fs_regression hs_regression"
	@echo "Reset cases: make reset_regression SEED=100"
	@echo "RX fault modes: make fault_regression SEED=100"
	@echo "Random suite: make random_regression SEED=100 RANDOM_RUNS=1"
	@echo "Full suite: make full_regression SEED=100"
	@echo "Compile/elaborate: make compile"
	@echo "Random tests never require USB_SPEED; speed is randomized per packet."
