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

## 2026-12-02 — Noiseless feasibility mock

- Added `tests/feasibility_level_tracking.py` on `feasibility`; SV link unchanged.
  Reproduces PRBS13, Gray mapping, DAC scaling, ADC rounding/clamps, slicer ties,
  and decision-directed updates. Run with Python; requires NumPy and Matplotlib.
- Swept 792 MZM configurations; 577 were monotonic, distinct-level, and unclipped.
  Oracle made no errors in those cases; 57 cases with fixed errors also achieved
  zero adaptive steady-state errors and correct level capture (one PRBS phase).
- Selected static example: Vpi=6 V, TIA=2 kohm, 2 mW laser, quadrature, mu=1/64.
  Frozen thresholds [-16.5,0,16.5] versus true codes [-44,-17,17,44]: fixed
  8194/32768 errors; oracle/adaptive 0/32768. Adaptive had 12 transient errors.
  The correction includes MZM gain mismatch, not curvature alone.
- Matched-outer-span curvature control gave zero errors in all receivers;
  a compressed case trapped adaptation through unvisited outer classes.
- Bias ramp after actual nominal decision-directed convergence: frozen nominal
  4330/98304 errors, oracle/adaptive 0/98304; peak threshold RMSE 0.777 LSB.
- CSVs, JSON parameters/counts, and inspected plots are in `results/feasibility/`.
  These are short deterministic Python results, not xrun validation or physical BER.

## 2026-12-02 — Save the ideal SystemVerilog reference

- Added `tb_ideal_characterization` and file list: explicitly sets 2 kohm at the
  top level, calibrates thresholds to the quantized linear levels, and saves a
  JSON summary, 128-bin ADC histogram, and calculated-versus-measured level CSV.
- Threshold parameters now accept real midpoints; original 5 kohm defaults and
  -42/0/+42 behavior are preserved. The 2 kohm reference is -25/-8/+8/+25 with
  -16.5/0/+16.5 thresholds; no MZM or noise was added.
- Added a Python plotter that reads the saved measurements. Run directly with
  xrun; removed the wrapper and its generated source/metadata copies.
- Consolidated stage-1 output in `results/ideal_smoke_2k`; removed the unused
  `ideal_linear_2k` directory. Git commits retain code/results; reruns replace
  measurements in the same folder. Regenerate the plot after each run.
- Retained the 2 kohm local check: 128,000 bits, zero errors, no ADC overrange or
  optical clamping. The 5 kohm result folder was removed by the user and is not
  part of the comparison. New-bench xrun validation is pending.
  The user's earlier server run was at effective 5 kohm, not 2 kohm (top-level override).
