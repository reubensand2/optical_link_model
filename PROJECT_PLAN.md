# Adaptive PAM4 threshold calibration: proposed project plan

Based on the working tree inspected on November 12, 2026. This is a proposed
implementation sequence; no receiver or channel changes have been made.

Baseline observation on November 12: the emitted simulation ran to completion
with 1,280,000 compared bits and zero errors (vvp exit 0). A local abnormal
Icarus compiler exit was also observed, but the user reports that the documented
flow runs successfully. This is not a project blocker. Xcelium/xrun on the server
is the primary target; Icarus is an optional local compatibility check.

## Current model

The complete path is PRBS13 -> mapper -> TX DSP -> serializer -> DAC ->
linear/clipped optical intensity transfer -> power-loss-only fiber -> photodiode
-> TIA -> unity VGA/CTLE -> ADC -> RX DSP -> slicer -> demapper -> checker.

- Nominal rate: 53.125 GBd PAM4, one ADC sample per symbol, 64 samples per group.
- Seven-bit DAC/ADC defaults; nominal received codes -63, -21, 21, 63.
- RX DSP sign-extends into 12-bit integer code units. Both FIR interfaces are unused.
- Slicer thresholds are fixed at -42, 0, 42; ties choose the upper interval.
- RX processing uses valid strobes on the sample clock. This is behavioral timing,
  not an implementation of 53.125 GHz digital arithmetic.
- No noise, bandwidth limitation, jitter, or operating-point drift is present.
- The checker acquires phase from the first 13 bits of its first enabled word;
  those seed bits must be correct. Errors elsewhere in that word do not corrupt
  the reference, but are excluded from counts. Its ready flag does not
  independently establish correct lock.
- The current testbench measures 10,000 words (1,280,000 bits), whereas the README
  records results from earlier, different test cases. Reconcile these during baseline work.

## 1. Establish trustworthy measurement

Preserve the current ideal-link test as a regression. Target portable
SystemVerilog suitable for xrun; local Icarus behavior is secondary.
Add a dedicated calibration bench with a transmitted-symbol/bit reference and
explicit latency alignment, including any word-boundary offsets. That reference
must be confined to verification; adaptation receives only samples and decisions.
Do not infer PRBS phase from already impaired decisions for startup BER.

Log configuration, random seed, symbol index, sample, decision, four estimates,
three thresholds, clipping counts, and interval bit/error counts. Report startup,
steady-state, and drift-transient behavior separately. Use identical channel and
noise realizations for receiver comparisons.

Completion: ideal recovery with expected bit counts, a deliberate error counted
correctly, and reference alignment unchanged by received errors.

### Checker acquisition options discussed November 14

The existing independent-reference checker remains useful once its phase is
correct. The missing mechanism is validated acquisition, not a different PRBS.

- Candidate acquisition: load a nonzero 13-bit candidate from received data,
  validate against subsequent bits, and retry on failure. The remaining 115 bits
  in that first word can supply initial evidence, followed by additional words.
  Require an explicit validation length/error criterion before asserting lock.
  Do not count validation-selected samples as an unbiased BER measurement.
- Explicit seed/phase: use a known test start or synchronization marker to align
  a local reference. Knowing the TX reset seed alone does not determine the
  reference state at an arbitrary receiver enable time.
- Robust preamble: use a known training sequence, optionally at a reduced symbol
  rate. Slower signaling can reduce ISI but does not inherently remove static
  transfer nonlinearity, clipping, or offset. Switching rates adds clock/timing
  concerns; NRZ training alone does not initialize all four PAM4 levels.
- Verification reference: use independently aligned TX data in the testbench to
  measure startup errors even when the hardware-style checker is not locked.
  Never use this reference for decision-directed threshold updates.

Recommended measurement architecture: retain the hardware-style checker and add
the independent testbench scoreboard first; evaluate validated acquisition as a
separate checker enhancement. Separate clearing BER counters from losing PRBS
phase. During a measurement, avoid silently reseeding around error bursts; report
loss of lock and any excluded intervals explicitly.

## 2. Introduce controlled unequal spacing and runtime drift

Extend transmit/optical_device.sv with a selectable nonlinear transfer. Start with
a normalized polynomial containing quadratic and optional cubic terms, with its
linear setting reproducing the existing transfer. Keep SI-unit interfaces and
existing physical output-power bounds. Confirm monotonicity over the driven
voltage interval and avoid clipping in the core experiments.

Expose a runtime operating-point control for slow bias/curvature variation;
compile-time parameters alone cannot implement drift during a run. Separate
these controls from the receiver. Choose initial impairments that retain four
distinct levels and permit acquisition, then sweep toward the failure boundary.
Reduce TX gain or increase ADC range if needed: the default outer level +63
already reaches the positive seven-bit ADC endpoint.

First characterize noiseless received centroids and adjacent spacings. Then add
a seeded, configurable Gaussian voltage-noise source before the ADC as a
controlled benchmark, explicitly distinguished from a physical optical-noise model.
Record its differential RMS amplitude and ADC clipping rate.

Completion: repeatable unequal level spacing, controllable drift, and a documented
unclipped operating range. Choose a discriminating scenario through a sweep rather
than assuming every unequal-spacing case produces fixed-threshold errors.

## 3. Implement decision-directed level tracking

Modify receive/rx_slicer.sv or add a tightly coupled estimator. Keep a fixed mode
and separate adapt-enable/freeze controls. Initialize four ordered centroids in
ADC/DSP code units, nominally [-63, -21, 21, 63].

For received sample x and decided level index k:

    L[k] <- L[k] + mu * (x - L[k])
    T[j] = (L[j] + L[j+1]) / 2, j = 0, 1, 2

Update only the selected centroid. These are conditional-mean estimates based on
receiver decisions, not guaranteed true transmitted-level means when decisions
are wrong. Midpoints are the chosen rule; do not claim universally optimal BER
thresholds under unequal noise distributions or residual ISI.

First implement a real-valued behavioral reference. Process each valid group in
temporal order, sample 0 through 63, using temporary state so each sample sees
the previous sample's update. Commit state once per group. Multiple nonblocking
assignments to the same estimate inside a loop would discard earlier updates.
Make update cadence explicit in symbols, with a counter that spans groups.

Expose estimates, thresholds, class visit/update counts, and guard events. Define
minimum spacing/order protection, unknown-input handling, reset, and empty-class
behavior. Document the initial acquisition range and failures caused by incorrect
decisions or unvisited classes. Confidence gating is optional after the basic loop
works; it changes the estimator and can starve updates.

Completion: adaptation-off reproduces fixed decisions; noiseless estimates track
known reachable levels; valid gaps freeze state; tests span multiple groups and
exercise reset, ties, missing classes, and invalid inputs.

## 4. Complete the core class-project experiment

Sweep nonlinearity, noise, drift speed, mu, and update interval. Suggested initial
mu sweep: 1/16, 1/64, 1/256; these are starting experiments, not validated settings.
Compare fixed nominal thresholds, decision-directed tracking, and an offline
oracle using transmitted labels to diagnose estimation bias. The oracle is a
verification benchmark only.

Define convergence before the sweep: all centroid errors within a stated ADC-code
tolerance for a stated sustained interval. Measure it in symbols and elapsed time.
Report centroid/threshold tracking RMSE against an independently calculated
noiseless reference, maximum transient error, sliding-window BER, and total counts.
Use enough observations to resolve the BER differences; zero observed errors
should be reported with the tested bit count, not as a proven zero BER.

Then compare fixed-point estimates with the real reference: fractional width,
mu = 2^-K shift updates, rounding, saturation, and update decimation. Avoid integer
updates that stall when small corrections truncate to zero. Report arithmetic and
state requirements per symbol/group and state the proposed parallel schedule;
behavioral loops do not establish hardware area, timing, or power.

Completion: repeatable plots of received distributions, centroid/threshold traces,
BER versus impairment, convergence versus mu, and tracking versus update rate,
plus a concise resource estimate. This is the minimum complete project.

## 5. Add bandwidth limitation and fixed equalization

Only after the core experiment, add a controlled channel/AFE memory model. Begin
with a documented causal sampled impulse response for algorithm verification;
use an oversampled real-number low-pass stage before the ADC if claiming a
particular analog bandwidth. Preserve sampling phase and characterize the
resulting symbol-spaced impulse response.

Implement a three-tap symbol-spaced fixed FFE in receive/rx_dsp.sv, with independent
RX coefficients rather than sharing TX fir_taps. Keep prior samples across
64-sample boundaries, and specify scaling, rounding, saturation, and latency.
Derive fixed coefficients from the configured channel offline; identify them as
fixed channel-informed coefficients, not background adaptation.

Compare four modes under the same impairments: fixed thresholds/no EQ; tracking/no
EQ; fixed thresholds/FFE; tracking/FFE. Include identity-channel and group-boundary
checks. Measure residual ISI, noise enhancement, BER, and added arithmetic/storage.

## 6. Optional research extensions

Choose a DFE or adaptive FFE only if the fixed-FFE comparison is complete. A DFE
needs correctly scaled reconstructed amplitudes, decision history across groups,
and error-propagation measurements. Adaptive FFE work needs an explicit error
target in output code units, gain/scale control, and a staged schedule for jointly
adapting taps and centroids. Test each loop independently before enabling both.
Physical modulator transfer, optical noise, ADC mismatch, and implementation-level
parallelism can follow according to the broader research question.

## First implementation increment

Finish measurement alignment and the repeatable baseline; add a static nonlinear
transfer; then integrate real-valued centroid tracking. Demonstrate fixed versus
adaptive behavior without ISI before adding noise/drift sweeps or equalization.

Reference for later LMS equalizer work and decision-directed error formation:
https://www.mathworks.com/help/comm/ug/adaptive-equalizers.html
