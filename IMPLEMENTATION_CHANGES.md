# Implementation changes

## 2026-11-15 — Validated PRBS13 acquisition

- Checker now validates a received candidate before asserting `ready`. Default:
  three consecutive matching words (371 validation bits after the 13-bit seed),
  configurable through `CHECK_ACQUIRE_WORDS` / `ACQUIRE_WORDS` (minimum 1).
- Mismatches, unknown data, or an all-zero seed reject acquisition and retry.
  Once locked, the reference runs independently; errors never silently reseed it.
- Added `check_clear_counts` / `clear_counts`: clear BER counters and last error
  results without losing phase. A coincident valid word advances phase but is
  excluded from counts. Disabling `check_en` still resets phase and measurement.
- Link bench waits for validated lock, clears counters, and checks the expected
  measured-bit count. Acquisition words are excluded; this is post-lock BER.
- Added a small directed checker bench and file list; run instructions and
  control semantics are in `tests/README.md`. Xrun is the primary target.
- Validation: local directed simulations passed with acquisition lengths 1 and
  3; full link measured 1,280,000 bits with zero errors. Xrun is unavailable
  locally, so server validation remains pending. Local Icarus still returned an
  abnormal compiler exit after emitting runnable files; all three vvp runs exited 0.

## 2026-11-30 — Refocused class-project plan

- Rewrote `PROJECT_PLAN.md` around the professor's six-part presentation story,
  with specific procedures, seven plot definitions, metrics, and completion gates.
- Core comparison is fixed thresholds versus known-level midpoint thresholds
  versus decision-directed tracking, using shared samples and measurement windows.
- Class scope is memoryless MZM distortion, equivalent Gaussian noise, convergence,
  and bias drift. FFE/DFE, dispersion/complex envelope, and fixed-point work move
  to future research. No simulator code or new simulation results changed here.

## 2026-12-02 — Simplified noiseless experiment sequence

- Replaced the noise study with four stages: ideal linear reference, static
  Vpi-based MZM characterization, fixed/oracle/adaptive correction, and one bias ramp.
- Limited the main deliverables to four figures for an eight-minute presentation
  and a report of at most ten pages. Added the expected numbers and findings per stage.
- Added an explicit feasibility/capture check: nonlinear spacing need not cause
  noiseless errors, and decision-directed tracking need not recover from wrong
  initial classifications. Improvement is tested rather than assumed.
- Retained stage branches and shared receiver comparisons. This update changes
  documentation only; no new simulations or receiver/device code were added.

## 2026-12-09 — ADC-aligned RX parallel clock

- ADC now generates `rx_clk_parallel` (sampling clock / 64), exposed by the link.
  Each rising edge occurs half a sample period after publication of a complete
  word; the clock remains low until the first word and has 50% duty cycle.
- RX DSP, slicer, demapper, rate-matcher interfaces, and checker use this clock.
  Valid signals remain, but represent parallel-cycle availability: ADC valid
  stays high after its first word, and continuous recovered traffic stays valid.
- Link bench keeps the checker enabled from startup, waits for validated lock,
  clears counters for one RX cycle, then counts words on RX clock edges.
- Added an ADC handoff test for sample order, no lost/duplicate groups, clock
  phase/period/duty cycle, and reset during a partial group. ADC group size must
  be even and at least two. Updated interface and run instructions in tests/README.md.
- Local vvp tests passed: ADC handoff/reset and 1,280,000 ideal-link bits with
  zero errors. Icarus emitted fresh runnable files but returned nonzero after
  warnings, as previously observed. Xrun server validation remains pending.
