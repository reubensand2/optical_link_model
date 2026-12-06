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

## 2026-12-02 — Static Vpi-based MZM transfer

- Replaced the linear optical-device equation with the lossless push-pull MZM
  cosine intensity transfer; defaults: Vpi=6 V, effective bias=-3 V, input power=2 mW.
- Exposed `MZM_V_PI` and `MZM_V_BIAS` at the link top level. Original linear
  constants remain reference values for the unchanged ideal characterization bench.
- Preserved the user's `int'()` rounding fix. User reports the ideal bench passed
  on xrun; no local simulations were run for this MZM edit.
- Receiver/testbench behavior is unchanged. The stage-1 bench assumes linear
  levels and clean fixed-threshold acquisition, so it is not yet an MZM BER bench.

## 2026-12-03 — MZM characterization independent of PRBS lock

- Completed `tb_mzm_characterization` and its file list. Checker stays disabled;
  after 20 startup ADC groups, it collects 1000 groups directly from `adc_valid`.
  No PRBS lock or correct recovered bits are required; the watchdog only bounds
  the wait for ADC activity. Link/checker modules needed no changes for this.
- Saves levels, histogram, oracle midpoints, signed decision margins, analog
  extrema, and overrange/power checks in `results/mzm_static_2k`. BER is explicitly
  not measured. Preserved `int'()` rounding and the separate stage-1 bench.
- Plan now distinguishes stage-3 initial calibration from stage-4 maintenance
  of a correctly established calibration; stage 4 freezes nominal MZM thresholds.
- Documentation/static checks only; no compilation or link simulation was run.

## 2026-12-04 — Frozen-threshold MZM BER protocol

- User confirmed stage-2 agreement between xrun and Icarus; preserved the updated
  linear/MZM plotting script.
- Added `tb_mzm_frozen_ber` and file list: acquires with static oracle midpoints,
  then switches to frozen linear thresholds while keeping checker phase intact.
  A word-mode marker aligns counter release with the first complete test word.
- Added optional runtime threshold inputs to the link/slicer. Existing benches
  keep parameter thresholds and tie unused inputs off; checker/model equations
  are unchanged. No adaptive algorithm is included yet.
- Saves BER summary and per-level error counts; asserts agreement between the
  checker error mask and the known noiseless-level/Gray-label prediction.
- Same `mzm_nonlinear` branch. Static checks only; experiment run left to user.

## 2026-12-04 — Decision-directed level tracking

- User confirmed frozen BER works on xrun/Icarus. Added optional slicer adaptation:
  four real level estimates, selected-class LMS-style updates, and three midpoint
  thresholds, processed in order within each 64-sample group. Default mu=1/64.
- Added adaptation enable/freeze, 1 LSB spacing guards, class-visit/unknown counts,
  and linear-level initialization. Oracle acquisition never trains estimates.
  Older benches tie adaptation controls off. Real signals use `real`, not `wire real`.
- Added `tb_mzm_adaptive_ber` and file list: preserves checker phase, measures
  transient/steady BER separately, and saves a bounded end-of-group convergence
  trace plus final estimates/error metrics. Characterization plotter unchanged.
- Edits only: no compiler, simulation, or test script was run. Branch unchanged;
  the user will create the adaptive branch and validate results.

## 2026-12-05 — Bias drift and frozen MZM calibration

- User confirmed static adaptation on both simulators; working branch is
  `mzm_w_bias`. Added runtime MZM bias offset; all earlier benches tie it to zero.
- Added `tb_mzm_bias_drift` and file list: one shared ADC/DSP stream feeds frozen,
  current-oracle, and continuously adaptive receivers. After nominal calibration,
  `adapt_freeze` holds one tracker's learned MZM midpoints near -30.5/0/+30.5.
  Linear-reference thresholds are not this experiment's frozen baseline.
- Default offset is +0.6 V over 1024 groups, with pre/post holds. Oracle values
  and phase markers are aligned to sampled groups; checker phase stays intact.
- Saves tracking CSV and per-phase BER/error metrics; checks unchanged frozen
  estimates, headroom, sample labels, and checker masks. No compilation or link
  simulation was run; user validation is pending.

## 2026-12-05 — One Gaussian-noise drift comparison

- User reported clean drift BER: frozen 5109/172032; oracle/adaptive 0/172032.
  Added one shared differential-voltage noise input before the ADC; older
  benches tie it to zero. The drift bench defaults to 3 LSB RMS (93.75 mV),
  seeded with 20261205. Acquisition/calibration stay noiseless.
- `NOISE_SIGMA_LSB=0` restores the clean experiment. Noisy output defaults to
  `results/mzm_bias_drift_noise_2k`, preserving prior results. No sweep was added.
- Verification now captures TX symbol labels at the ADC edge instead of inferring
  classes from noisy codes. Labels never enter adaptation. Oracle errors are
  allowed with noise; summary logs measured noise statistics and overrange.
- No compilation or simulation was run; noise results await user confirmation.
