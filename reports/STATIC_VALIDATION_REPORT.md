# Static validation report – USB 2.0 PHY UVM update

Date: 2026-12-02

## Scope

Validated the updated source tree against the uploaded `Digital PHY Test Plan` workbook and the requested test inventory. These checks are static/source-level checks and Makefile dry-runs only. They are not a substitute for SystemVerilog compilation, elaboration, simulation, or UCIS coverage analysis.

## Static checks

| Check | Result | Evidence |
|---|---|---|
| Plan rows extracted from workbook | PASS | 33 data rows; workbook introductory note still says 27 grouped tests |
| Test-plan ID inventory | PASS | PHY-01..PHY-14 and PHY-16..PHY-34; PHY-15 absent |
| Distinct UVM plan test classes | PASS | 33 unique `usb_phy_*_test` classes in `test/usb_phy_plan_tests.sv` |
| Makefile plan inventory | PASS | 33 unique names; exact set match with class declarations |
| UVM package include paths | PASS with tool include exception | All repository source includes exist; `uvm_macros.svh` is supplied by the external UVM installation |
| Verification hierarchy scan | PASS | No `dut.` or `DUT.` references under `apb_agent/`, `serial_agent/`, `env/`, `test/`, `test_pkg/` |
| Random target command-line audit | PASS | `random_tx`, `random_rx`, `random_fault`, `random_cdr`, `random_eb`, `random_mixed` do not emit `+USB_SPEED` |
| Directed Makefile dry-run | PASS | Directed command generation with `USB_SPEED=2` |
| Reset regression Makefile dry-run | PASS | `reset_regression` parses and expands |
| Full regression Makefile dry-run | PASS | `full_regression` parses and expands |
| SVA integration | PASS static | `usb_phy_top_assertions` module exists and is instantiated in `top_tb.sv` |
| RTL hierarchy dependency removal | PASS static | The two legacy `dut.*` testbench probes were removed; overflow tie-off is documented as unobservable and not sampled as real status |

## Simulator and execution status

No `xrun`, `irun`, `iverilog`, `verilator`, `slang`, or installed Python SystemVerilog parser was found in this environment. Therefore:

- Xcelium compile: **NOT EXECUTED**
- Elaboration: **NOT EXECUTED**
- Directed simulations: **NOT EXECUTED**
- Random simulations: **NOT EXECUTED**
- Full regression: **NOT EXECUTED**
- UCIS coverage database / measured coverage percentages: **NOT GENERATED**

The Makefile dry-run confirms command construction only; it does not prove that any command compiles or passes.

## Sign-off status

**FAIL / NOT VERIFIED.** The testbench contains 33 distinct selectable plan test classes, including a dedicated PHY-02 SIE byte-count/phase sequence and PHY-07 explicit packet-length sweep, an independent digital wire/reference model, scoreboard checks, top-level assertions, functional coverage groups, packet-level speed randomization and failure reporting. However, sign-off remains blocked by unimplemented HS RX/CDR, missing digital control/status interfaces for PHY-22..PHY-25, unobservable overflow cause, and unresolved architecture contracts for PHY-31/33/34. Simulation and coverage closure have not been executed.

## Known limitations that must remain visible

1. HS RX/CDR is not implemented in the supplied RTL revision; expected HS RX packets remain queued and must fail on missing receive data.
2. PHY-22..PHY-25 require control/status ports absent from the delivered PHY top. The tests emit an error rather than fabricating behavior.
3. Overflow cause is not a `phy_top` output. A legacy interface tie-off is not treated as a measured overflow result.
4. Fine-grain fractional/ppm source timing is outside the integer-cycle USB BFM's stimulus capability.
5. PHY-29 `CLK_HZ` parameter sweep is not enabled by the delivered top/filelist run matrix.
6. PHY-31 inter-packet-gap ownership and minimum threshold (OD-1) are unresolved in the source plan.
7. PHY-33 invalid SIE transaction response (OD-2) is unresolved in the source plan.
8. PHY-34 pass/fail latency limits are not supplied in the repository's available architecture documents.
9. PHY-07's zero-payload representation remains unverified because the uploaded interface contract does not define whether payload excludes PID/CRC or how a zero-data packet is represented by this byte-level PHY interface.

## Required next validation in a Cadence environment

1. Compile `sim/filelist.f` with the project's supported Xcelium and UVM 1.2 setup.
2. Fix syntax/elaboration/tool-compatibility issues without weakening expected behavior.
3. Run `reset_regression`, directed TX, directed RX, CDR, elastic, integration, then random regressions.
4. Confirm the expected HS RX failures and missing-interface errors are present and correctly classified.
5. Generate UCIS coverage, review every uncovered bin/cross and close only applicable implemented features.
6. Preserve failing logs and issue RTL/interface bug reports for every implementation gap.
