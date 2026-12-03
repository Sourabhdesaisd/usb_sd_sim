# USB 2.0 Digital PHY UVM Verification Environment

## Verification status

This repository contains an updated UVM 1.2 verification environment based on the uploaded USB PHY RTL repository and the workbook `USB_2_0_Digital_PHY_Final_testPlan(1).xlsx`.

**Current sign-off: FAIL / NOT VERIFIED.** The UVM environment and test-plan test classes have been updated, but Cadence Xcelium is not installed in the execution environment used for this delivery. Compilation, elaboration, and simulations have therefore **not been executed**. In addition, the RTL contains required implementation and interface gaps that intentionally produce UVM errors and prevent sign-off.

No DUT RTL was modified. The testbench uses the top-level `phy_top` ports and externally observable USB D+/D- bus behavior. No hierarchical DUT probes are used by the UVM source.

## Contents

- `rtl/`: supplied DUT RTL, unchanged.
- `apb_agent/`: PHY/SIE agent, transaction, driver, monitor and sequencer.
- `serial_agent/`: external USB peer BFM, peer monitor/driver, transactions, and actual DUT TX-pin checker.
- `env/`: environment/configuration, independent reference model, scoreboard, coverage, and top-level assertions.
- `test/`: existing directed tests plus 33 plan-specific UVM test classes in `usb_phy_plan_tests.sv`.
- `test_pkg/usb_phy_tb_pkg.sv`: package includes and factory registration visibility.
- `sim/Makefile`: Xcelium compile, individual test, per-speed and random regression targets.
- `sim/filelist.f`: simulation compilation filelist.
- `reports/`: implementation gaps and coverage closure status.

## Test-plan reconciliation

The source workbook contains **33 actual test rows**: PHY-01 through PHY-14 and PHY-16 through PHY-34. PHY-15 does not exist and has not been invented. The workbook's introductory text says “27 grouped tests”; that count conflicts with the 33 actual data rows. The test rows are preserved; the source workbook's count discrepancy is documented in the audit and traceability workbook.

Every test-plan entry has a distinct factory-registered class:

| Test ID | UVM class |
|---|---|
| PHY-01 | `usb_phy_reset_clock_mode_test` |
| PHY-02 | `usb_phy_tx_sie_protocol_test` |
| PHY-03 | `usb_phy_tx_encoding_test` |
| PHY-04 | `usb_phy_tx_eop_packet_test` |
| PHY-05 | `usb_phy_cdr_lock_recovery_test` |
| PHY-06 | `usb_phy_cdr_timing_stress_test` |
| PHY-07 | `usb_phy_rx_valid_packet_test` |
| PHY-08 | `usb_phy_rx_sync_guard_test` |
| PHY-09 | `usb_phy_rx_eop_line_fault_test` |
| PHY-10 | `usb_phy_rx_stuff_align_test` |
| PHY-11 | `usb_phy_rx_bus_reset_test` |
| PHY-12 | `usb_phy_rx_elastic_flow_test` |
| PHY-13 | `usb_phy_rx_elastic_overflow_test` |
| PHY-14 | `usb_phy_full_path_speed_test` |
| PHY-16 | `usb_phy_tx_random_traffic_test` |
| PHY-17 | `usb_phy_rx_random_packet_test` |
| PHY-18 | `usb_phy_rx_random_fault_recovery_test` |
| PHY-19 | `usb_phy_cdr_random_timing_test` |
| PHY-20 | `usb_phy_elastic_random_stress_test` |
| PHY-21 | `usb_phy_mixed_path_random_regression_test` |
| PHY-22 | `usb_phy_hs_reset_chirp_gap_test` |
| PHY-23 | `usb_phy_suspend_resume_gap_test` |
| PHY-24 | `usb_phy_port_detect_gap_test` |
| PHY-25 | `usb_phy_testmode_hub_gap_test` |
| PHY-26 | `usb_phy_rx_encoding_error_test` |
| PHY-27 | `usb_phy_rx_line_reset_error_test` |
| PHY-28 | `usb_phy_rx_buffer_error_test` |
| PHY-29 | `usb_phy_tx_data_rate_clk_test` |
| PHY-30 | `usb_phy_tx_line_integrity_test` |
| PHY-31 | `usb_phy_tx_inter_packet_gap_test` |
| PHY-32 | `usb_phy_tx_max_length_test` |
| PHY-33 | `usb_phy_tx_sie_contract_violation_test` |
| PHY-34 | `usb_phy_tx_latency_phase_test` |

Several plan classes deliberately reuse existing lower-level directed sequences and common UVM tests rather than duplicating stable bus-driving code. Each ID remains independently runnable with `+UVM_TESTNAME=<class>`.

## Architecture

### UVM component hierarchy

```text
 top_tb
  |-- phy_top DUT
  |-- usb_phy_if / usb_bus_if
  |-- usb_phy_top_assertions
  `-- usb_phy_tb_pkg
       `-- usb_phy_env
            |-- phy_agent
            |    |-- phy_sequencer
            |    |-- phy_driver
            |    `-- phy_monitor
            |-- usb_slave_model (external USB peer/BFM)
            |    |-- usb_bfm_sequencer
            |    |-- usb_bfm_driver
            |    |-- usb_bfm_monitor
            |    `-- usb_tx_wire_checker (observes actual DUT D+/D-)
            |-- usb_phy_reference_model
            |-- usb_phy_scb
            `-- usb_phy_coverage
```

### TX verification flow

1. A directed or random SIE sequence sends bytes using the existing PHY sequencer and driver.
2. The PHY monitor reports accepted SIE transfers to the scoreboard.
3. The independent TX wire checker observes only the DUT's public `dp`, `dm`, and `tx_valid` outputs.
4. The checker measures speed-specific symbol periods, reconstructs SYNC/data/EOP symbols, checks NRZI and stuffing, and decodes the observed packet.
5. The checker compares the observed packet against the independent expected packet constructed from accepted SIE bytes.
6. Missing, early-terminated, unexpected or mismatched wire packets are errors.

### RX verification flow

1. A peer sequence builds an external D+/D- waveform for the selected speed.
2. The peer BFM drives the `usb_bus_if`; the resolved bus connects to the DUT's top-level analog receiver inputs.
3. The external BFM independently checks its generated waveform against the protocol reference model before driving it when the packet is nominal and scoreable.
4. The expected RX packet is published to the scoreboard before the first SYNC symbol is driven.
5. The PHY monitor observes `DataOut`, `RxValid`, `RxActive`, `RxError`, `LineState`, SOP/EOP and public error status.
6. The scoreboard compares exact bytes, ordering, markers and status; watchdogs and end-of-test checks report packets that never arrive.
7. HS expectations are enabled, not waived. With the supplied RTL, HS RX output is absent and the relevant tests are expected to fail.

### Independent reference model

`env/usb_phy_reference_model.sv` provides speed-aware digital packet encoding and decoding. It models LS/FS/HS symbol polarity, 8-symbol LS/FS SYNC, 32-symbol HS SYNC, LSB-first NRZI data, bit stuffing at six consecutive ones, LS/FS SE0+J EOP, HS EOP and packet decoding/error classification. The model is independent of DUT hierarchy and DUT internal state. It is not an analog eye/jitter/channel model.

The model's integer clock periods (LS 320, FS 40, HS 1 at the current 480 MHz source clock) are the current digital simulation timing abstraction. Fine-grain ppm offsets and sub-clock jitter are not represented by the current BFM interface and are reported as gaps, not compliant stress coverage.

### Scoreboard

`env/usb_phy_scb.sv` checks accepted TX transactions, the TX pin checker stream, external-peer expected RX packets, observed RX byte ordering, SOP/EOP, RX error/status events, bus ownership/contention and packet completion. Expected RX packets are queued before drive. A watchdog reports expected data that never appears; `check_phase` reports unfinished expected packets. A missing packet is not treated as an empty pass.

### Assertions

`env/usb_phy_top_assertions.sv` contains top-level assertions for reset quietness, SIE stall stability, RX marker/valid consistency, RX active/error consistency, register hold while SIE clock-enable is low, speed stability during active packets, known output values, no TX SE1, TX/RX bus ownership and HS bus-reset indication. No hierarchical DUT signal is bound.

### Functional coverage

`env/usb_phy_coverage.sv` has TX packet, actual RX output, RX stimulus-attempt, RX status, speed transition, and TX/RX direction covergroups. Important crosses include speed × length, speed × pattern, speed × stuffing, speed × EOP, speed × stall, speed × fault, speed × timing, speed × direction and old-speed × new-speed. Impossible speed/EOP combinations are marked non-applicable; absent RTL features are not excluded. RX overflow observability is sampled as an interface-missing bin rather than treating a testbench tie-off as a real “no overflow” observation.

A `+COVERAGE_STRICT` run requires 100% of the configured covergroups. This is a closure gate, not a claim of closure. Given missing HS RX/CDR and unobservable overflow status, actual-output coverage cannot close on the present RTL revision.

## Packet-level random speed selection

Random tests do not use a `+USB_SPEED` run-wide setting. TX, RX, RX-fault, CDR, elastic and mixed-path random tests select LS, FS and HS on a packet-by-packet basis. A randomized three-speed permutation ensures all three modes occur within each consecutive three-packet window where applicable. The tests call `select_speed_when_idle()` or their equivalent and refuse to change speed while TX, RX or external peer drive is active. The test updates the PHY virtual interface and shared PHY/BFM configuration before the next packet.

The default TX and valid-RX random tests request 1500 packets, giving at least 500 packets per speed. The tests fail if the configured packet count does not achieve 500 per speed. Random RX packets randomize payload length, content pattern, phase and inter-packet gap; HS SOF/normal EOP is randomized only for HS. Random fault tests randomize speed, fault kind, fault byte position, payload and recovery gap. CDR stress randomizes phase and available integer-cycle LS jitter but reports the missing programmable ppm/sub-clock controls. Elastic stress randomizes packet size, speed, gate phase/hold and recovery gap. Mixed path randomizes packet content, speed, payload length, and alternates randomized TX/RX direction in balanced three-speed windows.

## Simulation setup and commands

Use Cadence Xcelium with UVM 1.2 available in the simulator environment. Run from `sim/`:

```bash
cd sim
make compile
```

Directed tests take a speed argument (`0=LS`, `1=FS`, `2=HS`):

```bash
make run TEST=usb_phy_tx_encoding_test USB_SPEED=0 SEED=10
make run TEST=usb_phy_tx_encoding_test USB_SPEED=1 SEED=10
make run TEST=usb_phy_tx_encoding_test USB_SPEED=2 SEED=10
make run TEST=usb_phy_rx_valid_packet_test USB_SPEED=1 SEED=10
```

Random tests do not accept or need a simulation-wide speed:

```bash
make random_tx SEED=100
make random_rx SEED=200
make random_fault SEED=300
make random_cdr SEED=400
make random_eb SEED=500
make random_mixed SEED=600
```

The random targets pass the seed and the iteration controls, but not `+USB_SPEED`. To run one directly:

```bash
make run_random TEST=usb_phy_tx_random_traffic_test SEED=12345
make run_random TEST=usb_phy_rx_random_packet_test SEED=12345
make run_random TEST=usb_phy_rx_random_fault_recovery_test SEED=12345
make run_random TEST=usb_phy_cdr_random_timing_test SEED=12345
make run_random TEST=usb_phy_elastic_random_stress_test SEED=12345
make run_random TEST=usb_phy_mixed_path_random_regression_test SEED=12345
```

Regression targets:

```bash
make directed_regression USB_SPEED=0 SEED=100
make ls_regression SEED=100
make fs_regression SEED=100
make hs_regression SEED=100
make reset_regression SEED=100
make fault_regression SEED=100
make random_regression SEED=100 RANDOM_RUNS=1
make full_regression SEED=100
```

Each run creates a log named with test name, speed tag (or `per_packet_speed`), seed and run index. Replay by rerunning the same command with the same Xcelium seed and iteration arguments. For coverage closure, add `+COVERAGE_STRICT` through `EXTRA_ARGS`, e.g.:

```bash
make random_rx SEED=200 EXTRA_ARGS=+COVERAGE_STRICT
```

The exact supported Xcelium command-line options must be checked against the local Xcelium version and UVM setup. `make -n` is useful for inspecting generated commands without invoking a simulator.

## Debug workflow

1. Locate the first `UVM_ERROR` in the test log and identify Test ID, packet ID, speed, direction and fault type.
2. For TX, compare SIE accepted-byte logs with `USB_TX_WIRE` decoded bytes and the reference symbols. Inspect DP/DM and `tx_valid` in SimVision.
3. For RX, compare the peer packet ID/symbol log with the scoreboard's expected queue and PHY monitor transaction. Check `RxValid`, `RxActive`, `DataOut`, SOP/EOP, `RxError`, and status signals.
4. For speed changes, confirm the prior TX, RX and peer drive are quiescent before `usb_speed` changes.
5. Preserve genuine DUT failures. Change the testbench only when the testbench stimulus, monitor, reference model or checker is wrong. Do not suppress errors to obtain a passing run.

## Known RTL/interface limitations

- HS CDR is disabled in the supplied CDR RTL when `speed == 2'b10`; there is no HS recovered-sample path. HS RX is therefore not implemented by the supplied receiver architecture.
- RX overflow status exists internally in the RTL hierarchy but is not a `phy_top` output. The testbench's legacy interface field is tied off only to avoid an unconnected signal; it is not used as evidence of real no-overflow behavior. PHY-13/28 and EB random stress report the missing observability.
- PHY-22 HS reset/chirp/hub negotiation, PHY-23 suspend/resume/remote wakeup, PHY-24 connect/disconnect/termination/port detection and PHY-25 test-mode/hub control need top-level digital controls/status that are absent from this `phy_top` contract.
- PHY-29 `CLK_HZ` parameter sweep and non-integer-divisor characterization are not selectable from the current testbench top/filelist.
- PHY-31 inter-packet-gap ownership and minimum requirement are unresolved in the source plan (OD-1). PHY-33 invalid-SIE response and PHY-34 latency bounds require an architecture contract (OD-2 and latency spec). Measurements are useful, but cannot establish pass limits without that source.
- PHY-02 underrun pulse is an internal signal in the supplied design and cannot be checked under the no-hierarchical-probe rule. External truncation/recovery can still be checked.
- PHY-12/13/20/28 internal elastic-buffer prefill/pointer/overflow causes are not top-level outputs. Public data order/valid/error behavior remains observable.
- The source workbook requests a 0-byte RX payload case. The peer abstraction currently models PHY octets and requires at least one driven byte; a true zero-data packet needs the packet-envelope contract (PID/CRC ownership) clarified before it can be modeled accurately.

## Verification sign-off

Do not mark the environment or RTL as passed from static inspection. Current status is **NOT EXECUTED** for compile/simulation and **FAIL** for sign-off because of known missing HS RX/CDR functionality and missing mandatory interface controls/observability. Read `reports/IMPLEMENTATION_GAP_REPORT.md` and `reports/COVERAGE_CLOSURE_STATUS.md` for the itemized status.

## Final static validation and sign-off status

The updated source tree passed static checks for the 33 named UVM test classes, Makefile inventory matching, repository include paths (excluding the external UVM macro include), absence of hierarchical DUT references, random command-line speed independence, and Makefile dry-run generation. See `reports/STATIC_VALIDATION_REPORT.md`.

No supported HDL simulator or SystemVerilog parser is installed in the delivery environment. Compilation, elaboration, simulation, regression and UCIS coverage measurements are therefore **NOT EXECUTED**. Functional coverage is implemented with strict closure checks but is **NOT CLOSED**. Overall verification sign-off remains **FAIL / NOT VERIFIED** because of the documented mandatory RTL/interface gaps.
