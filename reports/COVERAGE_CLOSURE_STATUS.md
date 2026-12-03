# USB PHY functional coverage closure status

**Coverage status: NOT EXECUTED / NOT CLOSED.** Covergroups and a strict closure gate are implemented in `env/usb_phy_coverage.sv`, but no Xcelium simulation or coverage database was produced. Consequently covered-bin counts and numeric coverage percentages are unknown and must not be invented.

## Coverage groups and closure gates

| Group | Main coverpoints/crosses | Closure expectation | Current limitation |
|---|---|---|---|
| `cg_tx` | Speed, length, payload pattern, SOF, stuffing, stall, EOP, inter-packet gap; speed × length/pattern/stuff/EOP/stall | All applicable TX bins and crosses hit | Requires Xcelium run; TX implementation not yet simulation-verified |
| `cg_rx_actual` | Actual DUT RX speed, length, clean/error, stuff/align/line/SYNC/reset, overflow observability; speed × error/stuff | LS/FS and HS actual-output bins, status bins and packet bins hit | HS RX absent; overflow cause interface missing; these bins must remain visibly incomplete |
| `cg_rx_attempt` | Peer speed, length, payload pattern, fault kind/position, phase, jitter, EOP; speed × fault/pattern/EOP/timing | Stimulus bins and applicable crosses hit, including HS attempts | Stimulus coverage is possible even when the DUT lacks HS RX; it cannot substitute for actual-output coverage |
| `cg_status` | Speed × RX stuff/align/line/SYNC/reset status combinations | All required public statuses observed | Only public output status is sampled; overflow cause is not a `phy_top` output |
| `cg_speed_transition` | Old speed × new speed | All legal idle transitions hit | Requires random-speed simulation |
| `cg_direction` | TX/RX direction × speed, length | All TX/RX speed bins hit | Mixed-path random test uses balanced three-speed direction windows; requires simulation |

## Non-applicable combinations

The TX and RX-attempt speed × EOP crosses mark only protocol-impossible combinations as non-applicable: LS/FS use SE0-based EOP; HS uses HS EOP forms. These are not exclusions for missing DUT functionality. HS RX output bins, overflow observability, supported timing bins, and interface-required scenarios remain in coverage and/or the gap matrix and cannot be waived.

## Strict gate

Run with:

```bash
cd sim
make random_tx SEED=100 EXTRA_ARGS=+COVERAGE_STRICT
make random_rx SEED=200 EXTRA_ARGS=+COVERAGE_STRICT
make random_regression SEED=300 RANDOM_RUNS=1 EXTRA_ARGS=+COVERAGE_STRICT
```

The `check_phase` gate reports incomplete covergroups with `uvm_error`. It is not a pre-certified coverage percentage. A simulator-generated UCIS coverage report is still required for actual bin counts, cross bins, exclusions and closure evidence.

## Expected sign-off blockers

- HS RX actual-output coverage cannot close until an HS RX/CDR implementation exists and decodes peer traffic.
- Overflow positive/negative coverage cannot close through top-level pins until the overflow status is exposed.
- Timing offset bins beyond the available integer-clock BFM model cannot close until programmable fractional/ppm source timing is provided.
- PHY-22..25 feature coverage cannot close until the missing digital controls/status interface is implemented.
- PHY-29/31/33/34 require their parameter and architecture contracts before coverage can be declared complete.
