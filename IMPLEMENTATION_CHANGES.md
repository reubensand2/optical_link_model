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
