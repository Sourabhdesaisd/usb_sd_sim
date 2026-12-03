# USB 2.0 PHY – RTL implementation and verification gap report

## Evidence boundary

Audit inputs: uploaded repository `usb_phy_updated-main (5)(2).zip`, its `rtl/` and `env/top_tb.sv` sources, plus `USB_2_0_Digital_PHY_Final_testPlan(1).xlsx`. No RTL was modified. No hierarchical DUT probes are used in the testbench source. No Xcelium executable was available; all execution status is **NOT EXECUTED**.

## Key implementation gaps

| Feature / IDs | Classification | Evidence / reason | Verification treatment |
|---|---|---|---|
| HS RX and HS CDR (PHY-05..11, PHY-14, PHY-17..19, PHY-21, PHY-26..27) | NOT_IMPLEMENTED | `rtl/top.sv` gates CDR enable with `speed != 2'b10`; no HS recovered sampling/data-valid path is present in this revision. | Drive real HS peer traffic, keep HS expected bytes enabled, require bounded receive completion and compare outputs. Missing HS RX produces UVM_ERROR. |
| HS TX (PHY-03,04,14,16,29,30,32) | NOT_VERIFIED | TX datapath is present and has a public D+/D- interface. No simulation result is available in this delivery. | Pin-level wire checker compares observed symbols and decoded bytes. Do not claim PASS until Xcelium runs. |
| RX overflow cause (PHY-13,28,20) | INTERFACE_MISSING | `rx_eb_overflow` is not exposed as a `phy_top` output. `env/top_tb.sv` legacy interface field is tied to 0 and must not be treated as a functional indication. | Check public `RxError`, retained byte ordering and recovery where available; also emit UVM_ERROR for required overflow-cause observability. |
| HS reset/chirp/hub response (PHY-22) | INTERFACE_MISSING | No top-level chirp negotiation, hub response window, termination-select or related status controls. | Explicitly fail/blocked; require port/AFE/PHY integration control/status interface. |
| Suspend/resume/remote wakeup (PHY-23) | INTERFACE_MISSING | No suspend, resume, remote-wakeup state/control ports. | Explicitly fail/blocked; add power-state command/indication interface. |
| Connect/disconnect/port detect (PHY-24) | INTERFACE_MISSING | Pull-up/termination selection, connect/disconnect qualification and port-detect/squelch comparator status not exposed. | Explicitly fail/blocked; add port-detect and termination controls/status. |
| Test mode and hub/repeater (PHY-25) | INTERFACE_MISSING | TEST_SE0_NAK, TEST_J, TEST_K, TEST_PACKET, hub TEST_FORCE_ENABLE and role selection are absent. | Explicitly fail/blocked; add SIE/port control and status contract. |
| CDR frequency offset and sub-clock jitter (PHY-06,19) | PARTIALLY_IMPLEMENTED | Current external BFM uses integer system-clock durations; phase and limited LS jitter can be applied, but programmable fractional/ppm source offset and fine FS/HS jitter are absent. | Nominal acquisition and available phase variation are exercised; required fine timing compliance emits UVM_ERROR. |
| TX underrun pulse (PHY-02) | INTERFACE_MISSING | Test-plan notes state `tx_underrun` requires hierarchical observation; this is prohibited by the no-hierarchy rule and is not a top-level port. | Check externally visible truncated TX and recovery; exact underrun pulse remains unverified until routed to a public verification interface. |
| Elastic-buffer prefill and pointers (PHY-12/13/20/28) | PARTIALLY_IMPLEMENTED | Public SIE stream is observable; internal prefill/pointers/overflow cause are not top-level outputs. | Check public data order, valid hold, packet-end and recovery. Internal cause/pointer closure remains unavailable. |
| `CLK_HZ` parameter sweep (PHY-29) | INTERFACE_MISSING | Top/testbench/filelist runs the default parameter; no selectable build matrix for project legal `CLK_HZ` values. | Default source period can be checked from pins; parameter sweep emits UVM_ERROR. |
| Inter-packet gap contract (PHY-31) | NOT_VERIFIED | Workbook note OD-1 says ownership between SIE and PHY and minimum gap are unresolved. | Measure end-of-EOP to next SYNC; emit UVM_ERROR because no authoritative bound/owner is defined. |
| SIE invalid-input response (PHY-33) | NOT_VERIFIED | Workbook note OD-2 requires the response policy for invalid valid/ready/data/tag behavior. | Assert SIE stability contract violations and measure public response/watchdog; emit UVM_ERROR until expected response is specified. |
| TX latency phase limits (PHY-34) | NOT_VERIFIED | Required min/max acceptance-to-SYNC and end-to-release limits are absent from supplied microarchitecture documents. | Measure public latency over phase offsets; emit UVM_ERROR until architecture limits are supplied. |
| Zero-data RX payload case (PHY-07) | NOT_VERIFIED | The peer model represents PHY octets and current sequence requires at least one byte. Packet-envelope ownership (PID/CRC) is not specified in the uploaded source pack. | Do not fabricate an empty packet result; clarify whether the requested length excludes PID/CRC and provide the PHY/SIE packet interface contract. |

## Test-plan count discrepancy

The workbook intro states “27 grouped tests”. The actual `Digital PHY Test Plan` data range contains 33 test rows: PHY-01..PHY-14 and PHY-16..PHY-34. PHY-15 is absent. The implementation contains one distinct UVM test class for each of those 33 rows. The count discrepancy is not silently changed in the source workbook.

## Required RTL/interface actions before sign-off

1. Implement and expose an HS RX/CDR sample/recovery path, then verify HS SYNC, NRZI, unstuffing, EOP, error classification and recovery.
2. Add a public overflow-cause status or a documented verification interface for overflow observability.
3. Add digital controls/status for reset/chirp negotiation, suspend/resume/remote wakeup, port detect/connect/termination and test-mode/hub behavior.
4. Route TX underrun indication through an allowed verification interface if it is a required externally checked feature.
5. Provide a configurable `CLK_HZ` build/run matrix and parameter constraints.
6. Resolve OD-1 IPG ownership/minimum gap and OD-2 SIE-contract violation response; publish latency bounds for PHY-34.
7. Provide the USB PHY Top Microarchitecture and CDR Microarchitecture documents referenced by the plan but missing from the uploaded repository.

## Sign-off rule

Overall status remains **FAIL / NOT VERIFIED** until mandatory tests pass, all required feature interfaces are observable, strict functional coverage closes, and Xcelium compile/elaboration/regression logs are reviewed.
