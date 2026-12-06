# ECE 598CR — Adaptive PAM4 Level Tracking for an Optical Receiver

**Title:** Decision-Directed Adaptive Threshold Calibration for a PAM4 IMDD Optical Receiver

**Updated:** December 2, 2026

**Scope:** SystemVerilog real-number simulation; Xcelium/xrun is the primary simulator.
Python is used for calculations, data analysis, and figures.

**Deliverables:** eight-minute presentation and a report of at most ten pages,
including figures. This plan replaces the earlier noise/equalization study.

## Story and research question

Start with the existing ideal linear optical link. Replace only its optical
transfer with the nonlinear intensity response of a Mach-Zehnder modulator
(MZM). Measure how the received levels change, compare three threshold rules,
and then test their response to a small bias drift.

**Question:** How much detection error can threshold placement correct in a
noiseless nonlinear optical link, and when can a decision-directed level tracker
approach known-level midpoint thresholds without knowing the transmitter model?

The main impairment is the MZM's nonlinear transfer, followed by variation of
its bias. Preserve the noiseless stages and the clean drift result. Following
the successful noiseless runs, add one simple Gaussian receiver-noise case to
stage 4; do not introduce a noise sweep, physical shot/RIN models, bandwidth
limitation, ISI, dispersion, timing errors, or ADC mismatch. Existing ADC
quantization/saturation is retained. Fiber loss remains zero. Report ADC
overrange if it occurs in the noisy run rather than attributing it to tracking.

The system runs at 53.125 GBd (approximately 18.824 ps/symbol). The intended
application is an ADC-based PAM4 IMDD optical receiver. A future 1310 nm/10 km
application motivates further work; these experiments do not model dispersive
propagation or establish Ethernet compliance.

## Existing foundation

The implemented path is PRBS13 -> Gray PAM4 mapping -> TX DSP/serializer -> DAC
-> optical device -> lossless fiber -> ideal photodiode/TIA -> ADC -> RX DSP
bypass -> slicer/demapper -> PRBS checker. ADC samples arrive in groups of 64.

Validated checker acquisition and counter clearing without losing phase are
implemented. The recorded local ideal-link result is 1,280,000 compared bits
with zero errors. Directed checker tests passed. Repeat the baseline in xrun
and record its result before producing final figures; server validation has not
been recorded in this plan.

Log major completed changes in `IMPLEMENTATION_CHANGES.md`. A written experiment
or anticipated outcome below is not an implemented or measured result.

## Important feasibility check before final experiments

A nonlinear curve does not guarantee noiseless errors. If all four received
levels remain in the correct fixed-threshold regions, fixed, oracle, and adaptive
receivers can all have zero measured BER despite different decision margins.
In particular, a centered quadrature MZM with matched outer levels can distort
spacing without making the original decisions wrong.

Conversely, if fixed thresholds misclassify noiseless levels, the adaptive loop
may also initially misclassify them. Its estimates can become biased and some
classes may receive no updates. Oracle recovery does not prove that the
specified decision-directed initialization can recover.

Before long BER runs, sweep a small number of physically stated MZM operating
points. Calculate their four noiseless ADC levels, classify them with the linear
thresholds, and run short adaptive capture tests from the linear-reference
initialization. Choose one representative monotonic, distinct-level, unclipped
case. Record gain/offset changes as well as unequal spacing: do not attribute a
pure amplitude-scale mismatch entirely to curvature.

Do not silently force a result by adding noise, clipping, labeled training,
random initialization, or undocumented gain changes. If static fixed-threshold
BER stays zero, report the margin change. If the adaptive loop cannot capture a
case the oracle corrects, that is a result and a limitation. Resolve this gate
before promising a particular BER improvement in the presentation. A separate
startup method or warm-start experiment would require an explicitly revised
protocol; do not introduce one without identifying it.

### Feasibility result (Python mock, December 2)

The initial noiseless sweep found working fixed/oracle/adaptive comparisons, so
noise is not required to proceed with a calibration/tracking demonstration.
A valid Vpi=6 V, 2 kohm TIA example changed linear codes [-25,-8,8,25] to MZM
codes [-44,-17,17,44]. Fixed thresholds [-16.5,0,16.5] gave 8194 errors in
32768 steady-state bits; oracle/adaptive gave zero, with 12 adaptive transient
errors. This includes a gain change as well as curvature. A matched-outer-span
control had zero errors in all modes, and a compressed case failed adaptive
capture. Slow drift also tracked without noise after nominal convergence.
See `results/feasibility/summary.json` and `IMPLEMENTATION_CHANGES.md` for counts,
parameters, and limitations. Reproduce the selected case in SV before treating
it as a project result; the mock does not validate pipeline/checker timing.

## 1. Ideal linear link — Explain and verify the reference

### What to do

1. Preserve the original 5 kohm ideal link as a regression. For the stage-1
   comparison reference, use the agreed 2 kohm TIA in the new characterization
   bench and retain the linear optical equation:

       Pout = P_bias + K * (v_p - v_n)

   Confirm the optical clamps are inactive for the four transmitted levels.
2. Explain Gray mapping: increasing levels -3/-1/+1/+3 correspond to 00/01/11/10.
3. Verify the 2 kohm received ADC codes -25/-8/+8/+25 and midpoint thresholds
   -16.5/0/+16.5 using the actual DAC, photodiode, TIA, and ADC scaling. The old
   5 kohm regression retains -63/-21/+21/+63 and -42/0/+42.
4. Acquire checker phase, clear counters, and count 1,000,000 words = 128,000,000 bits.
   Record errors, compared bits, thresholds, and any clipping.

### Results to produce

- **Figure 1:** compact system block diagram; identify the optical transfer and
  receiver thresholds as the locations changed in later stages.
- Baseline numbers: four levels, three thresholds, symbol rate, bit count, errors,
  and measured BER. These can be a small annotation rather than a separate plot.
- For zero observed errors, quote the one-sided 95% zero-error upper limit:

       p_upper = 1 - 0.05^(1/N) approximately 2.996/N

  At N=128,000,000, this is approximately 2.34e-8.

Run `xrun -64bit -sv -f tests/ideal_characterization.f -top tb_ideal_characterization
+MEASURE_WORDS=1000000` from the model root (on one command line). Save the stage-1
JSON/CSVs and plot in `results/ideal_smoke_2k`; version the code/results with git
commits, without per-run source snapshots or metadata copies. The retained local
2 kohm check passed 128,000 bits; the long server run is pending.
The user's earlier 128-million-bit server run used the original effective 5 kohm
gain: changing only the TIA module default was overridden by the top level.

The confidence statement assumes independent Bernoulli errors. This noiseless,
periodic simulation is deterministic, so label the limit as the conventional
statistical interpretation under that assumption, not proof of physical-link BER
or a new random trial for every repeated PRBS bit.

### Expected finding and completion gate

The ideal reference should reproduce zero measured errors. If it does not,
resolve measurement/scaling issues before adding the MZM. This stage establishes
the reference; it is not evidence of a realistic noiseless optical device.

## 2. Static MZM transfer — Characterize the impairment

### Model and parameters

Use the lecture's ideal intensity transfer with explicit voltage conventions:

    Pout = eta * P_laser/2 * [1 + cos(pi * (V_bias + V_diff)/Vpi)]
    V_diff = v_p - v_n

Vpi is the differential voltage change producing a pi change in arm phase
difference. V_bias is an effective differential phase-bias voltage, separate
from the DAC common-mode voltage. Choose the quadrature branch/drive polarity
that preserves increasing PAM4 order. For this ideal push-pull model the
per-arm excursions are +/-V_diff/2; do not multiply the differential drive by
two again. Keep eta=1 and fiber loss zero.

For example, v_p=V_CM+0.5 V and v_n=V_CM-0.5 V give V_diff=1 V. Each arm
has a 0.5 V data excursion about its common mode, but their difference is 1 V.
The MZM equation already uses that 1 V. The separate effective DC phase bias
does not change this definition of the data excursion.

Use the agreed Vpi=6 V, V_bias=-3 V (increasing quadrature), 2 mW laser input,
2 kohm TIA, 0.8 A/W responsivity, 0.8 mA TIA subtraction, and 4 V DAC/ADC ranges.
Vpi is illustrative within the lecture's typical 6–7 V silicon range. A nonzero
constant bias is an operating point, not drift. It becomes drift only when
varied during the run. Calculated ADC levels are -44/-17/+17/+44 and their
midpoints are -30.5/0/+30.5; the user will verify them in xrun.

The old exploratory kappa settings and -20/0/+20 thresholds are not adopted:
changing to Vpi requires recalculating levels and headroom. Preserve the original
linear reference. Initially keep its DAC/receiver settings; if the MZM clips,
choose a documented common gain/range or drive configuration and rerun the
linear reference too. Retain its resulting thresholds as the fixed comparison.
Do not compare mismatched scales without explaining the mismatch.

### What to do

1. Implement the MZM as a small separate module and preserve the linear device.
2. Compute Pout for the four electrical levels, then propagate through the ideal
   photodiode, fixed TIA DC subtraction/gain, and actual ADC quantizer.
3. Use `tb_mzm_characterization` with the PRBS checker disabled. After 20 startup
   ADC groups, collect 1000 valid groups directly from `adc_valid`; do not wait
   for checker lock, correct recovered bits, or the old linear-level assertions.
   Save the histogram, levels CSV, and JSON in `results/mzm_static_2k`. This is
   characterization only, with no BER result or zero-error upper bound.
4. Verify calculated values against steady-state simulation samples. No noise
   means each symbol class should have a single code for a fixed operating point.
5. Record level means, adjacent spacings, midpoint thresholds, gain/offset
   changes, and ADC headroom. Verify monotonic order and distinct ADC codes.
6. Use the saved four levels to establish the stage-3 oracle benchmark. This
   bench does not yet implement acquisition switching, adaptive tracking, or BER.

### Results to produce

- **Figure 2, panel A:** linear and MZM transfer curves; x = differential drive
  voltage (V), y = optical power (mW); mark the four electrical input levels.
- **Figure 2, panel B:** the four true received ADC levels, frozen linear
  thresholds, and oracle midpoint thresholds, clearly distinguished. Use stems
  or level markers; do not imply a noisy distribution or analog eye diagram.
- Numbers: Vpi, V_bias, drive swing, optical power, four ADC levels, three
  spacings, three true midpoint thresholds, and minimum fixed decision margin.

Define signed decision margin for each true class as distance to its applicable
lower/upper decision boundaries, taking the smaller distance for an inner class.
Outer classes have one decision boundary. Negative margin means misclassification;
zero means the exact tie rule must be inspected. Report margin in ADC LSB.

### Expected finding and completion gate

The transfer curve should explain the changed spacing and threshold locations.
The linear thresholds may or may not produce errors; do not predict a BER number
until the operating point is verified. BER is not a separate required output of
this stage because it depends on the chosen threshold rule. If shown here, label
it specifically as frozen-linear-threshold BER; the complete comparison follows.

## 3. Static correction — Fixed versus oracle versus adaptive

**Framing: initial calibration.** Frozen linear thresholds illustrate calibration
mismatch, oracle midpoints provide an achievable static-calibration benchmark,
and adaptation initialized from the linear levels demonstrates decision-directed
convergence toward that benchmark. All receivers see the same static MZM signal.

### Three receivers on the same samples

- **Frozen linear reference:** use the thresholds established in stage 1, with
  no recalibration after inserting the MZM. State their numeric values.
- **Oracle midpoint:** use the true four received ADC levels L_k* at the selected
  MZM operating point, with T_j* = (L_j* + L_(j+1)*)/2. Derive these analytically
  or from a separate noiseless characterization run; freeze them for this stage.
- **Adaptive:** initialize the four estimates from stage 1, then update only the
  class selected by the current receiver decision:

       Lhat_k <- Lhat_k + mu * (x - Lhat_k)   for decided class k only
       That_j = (Lhat_j + Lhat_(j+1)) / 2

The oracle has system knowledge; adaptation receives only samples and its own
decisions. Do not use transmitted labels, true levels, or oracle thresholds in
its update. Compare against an oracle midpoint benchmark, not an 'optimal'
threshold search: with four distinct noiseless codes, many thresholds give zero
BER and an empirical BER minimizer is not unique. Midpoints are a reproducible,
maximum-symmetric-margin choice between adjacent codes.

First implement real-valued estimates in ADC-code units. Process valid groups
chronologically, sample 0 through 63, with temporary state; each decision uses
thresholds before that sample's update. Preserve state across groups and hold it
on invalid cycles. Unknown inputs skip estimator updates and remain invalid
receiver decisions. Keep unvisited estimates unchanged. Reject/count updates
that would violate ordered estimates with 1 LSB minimum adjacent spacing; do not
sort estimates and relabel classes.

### Procedure and compact test set

1. Use one shared ADC sample stream feeding the three receiver/checker branches.
   Keep receiver latency and BER windows identical; do not build a full scoreboard.
2. With the static MZM already active, temporarily use oracle midpoint thresholds
   to establish clean PRBS phase. The checker remains enabled afterwards; do not
   loosen validation to acquire from systematically misclassified data.
3. At a documented boundary, switch each receiver to its test threshold rule and
   initialize adaptive estimates from the linear levels. Acquisition must not
   train those estimates. Pipeline-align the switch and counter clears, preserve
   checker phase, and count the common transient from the first full affected
   recovered word. This controlled acquisition is not unaided cold-start proof.
4. Start with mu=1/64. Run only mu=1/16 and 1/256 as a small convergence comparison.
   Select one primary setting; there is no noise-induced misadjustment study.
5. Allow 65,536 settling symbols initially, then measure the same 640,000-symbol
   steady-state window for all receivers. Keep adaptation enabled. Report failure
   to converge within the budget rather than moving the window per receiver.
6. Log per-class visit counts to distinguish correct tracking from class starvation.

The first stage-3 implementation is `tb_mzm_frozen_ber`: oracle acquisition,
runtime switch to frozen linear thresholds, and a pipeline-aligned counter clear
without losing checker phase. Run with `tests/mzm_frozen_ber.f` and save to
`results/mzm_frozen_linear_2k`. It measures only the frozen receiver for now;
the static oracle BER comparison and adaptive loop remain subsequent work. User
confirmation of this new bench is pending; stage-2 MZM characterization has been
confirmed to agree between xrun and Icarus.

The frozen BER bench has since been confirmed on both simulators. The adaptive
implementation is now in `rx_slicer` with its own `tb_mzm_adaptive_ber` bench:
oracle acquisition with estimates held at the linear initialization, then
decision-directed updates and a separately counted settling/steady-state window.
Outputs go to `results/mzm_adaptive_2k`, including a bounded convergence trace.
No adaptive compilation/simulation result is claimed yet. The current code
remains on the user's existing branch; branch creation is left to the user.

### Results to produce

- **Figure 3:** four estimated levels versus symbol index, with true levels as
  dashed references, or three threshold trajectories if clearer. Include an
  aligned threshold-error panel. Use one primary mu; keep alternative settings
  in a compact report inset or backup material.
- **Numeric comparison:** for all three receivers report transient errors/bits,
  steady-state errors/bits and BER, final three thresholds, minimum decision
  margin, convergence time, and any guard/starvation events. Avoid a separate
  large BER plot: three numbers or a small summary are sufficient.
- Threshold RMSE = sqrt(mean_j[(That_j - T_j*)^2]) in LSB. Also report maximum
  absolute threshold error. Do not equate the internal residual x-Lhat_decided
  with true estimation accuracy.
- Define convergence as threshold RMSE below 0.05 times the minimum true level
  spacing for four consecutive 64-symbol groups. Fix this criterion before runs;
  report the first qualifying time in symbols and ns, or 'not converged'.

### Expected findings and interpretation

Oracle BER should be zero when all four noiseless ADC levels are distinct and
ordered; failure requires debugging the model, rounding/ties, or alignment.
Frozen-threshold BER is determined by which levels cross its decision boundaries.
Predict it from the actual transmitted class frequencies and Gray-label Hamming
distances, then verify using the checker. Do not assume perfectly uniform PRBS
class counts over a finite window.

Adaptive correction may reach zero steady-state BER if it captures all classes.
Larger mu should shorten correctly classified level-estimation transients; no
noise-driven steady-state error floor is expected. Wrong decisions may instead
lead to biased equilibria and unvisited classes. Report these outcomes rather
than promising oracle-level recovery from every linear-reference initialization.
BER can reach zero before thresholds reach the oracle midpoints, which is why
threshold error and decision margin are required alongside BER.

## 4. Small bias drift — Background tracking

**Framing: maintaining calibration during operation.** Start with correctly
calibrated static-MZM thresholds. Freeze that calibration in the fixed receiver;
the oracle follows the true drifting levels and adaptation estimates their
movement. This isolates tracking from the stage-3 initial calibration mismatch.

### Main comparison and procedure

Use one slow bias ramp, with endpoint holds, and the selected mu. Start from the
verified static operating point and converged adaptive estimates. The initial
ramp duration is 65,536 symbols (approximately 1.234 microseconds); choose a small
endpoint shift using the characterization calculations so codes remain distinct,
monotonic, and unclipped. Record the shift in volts and equivalent phase radians.
This is an accelerated controlled drift profile, not a measured thermal dynamic.

The fixed comparator is the stage-3 oracle threshold set, now frozen at
its initial value. This isolates failure to track from initial calibration error.
The other two receivers are current-bias oracle midpoints and continuously
adaptive thresholds. Keep exactly three primary curves; do not use the frozen
linear thresholds as this stage's fixed baseline. If the adaptive static case
failed to converge, resolve or report that
limitation before claiming a successfully initialized drift experiment.

Implementation: `tb_mzm_bias_drift` on `mzm_w_bias`, with a shared ADC/DSP stream
for all three receivers. Both trackers first converge at nominal bias, then one
freezes its calibrated estimates (approximately -30.5/0/+30.5 midpoints) while
the other continues updating. The oracle and phase tags follow each sampled
group through the pipeline. Earlier static benches tie the added runtime bias
offset to zero. Static adaptation was confirmed on both platforms; drift results
are pending user validation.

The implemented initial profile is 64 pre-drift groups, 1024 ramp groups, and
256 post-drift groups, after 1024 calibration groups. Bias offset is 0 to +0.6 V
(0 to +0.314159 rad), constant within each ADC group. This replaces the earlier
unspecified small endpoint shift with one explicit starting experiment; use
`RAMP_WORDS` and `DRIFT_DELTA_V` to vary it if needed. No local run is claimed.

The user subsequently reported the noiseless result: frozen MZM 5109/172032
errors/bits; oracle and adaptive each 0/172032. Preserve that result. Add one
sampled Gaussian ADC-input noise case at sigma=3 LSB (93.75 mV differential RMS),
seed 20261205, with the same bias profile and three shared-sample receivers.
Acquire/calibrate without noise, then enable noise for all measured phases.
Use `results/mzm_bias_drift_noise_2k`, keeping the clean folder separate.

This small extension illustrates residual random errors and estimator jitter;
it does not change the initial-calibration story or require another figure/SNR
sweep. Keep the existing known-noiseless midpoint oracle, with its scope stated.
Verify errors using TX labels captured at ADC sampling time, not by inferring
classes from noisy ADC codes. Labels are verification only. Report actual error
counts, measured noise RMS, and overrange; nonzero oracle/adaptive BER is allowed
but not guaranteed for a finite run. Noise results remain unverified until run.

Update the runtime oracle from the known bias and noiseless ADC conversion, not
from adaptive estimates. Quantization may make true means/thresholds move in
steps. Preserve checker phase and include the entire drift transient. Do not
reset or reacquire around errors. Use common fixed measurement windows.

### Results to produce

- **Figure 4:** aligned panels of bias versus time, adaptive/oracle thresholds
  versus time, and maximum or RMS threshold error. Overlay frozen thresholds.
  Mark ramp start/end. Use ADC LSB for threshold/error axes.
- Numeric pre-ramp/during-ramp/post-ramp errors and bits for the three receivers,
  drift threshold RMSE, peak threshold error, minimum decision margin, and
  post-ramp recovery time using the same convergence criterion.
- Windowed BER is optional and only included if it adds information. A noiseless
  trace may be entirely zero; avoid spending a figure on empty BER curves.

### Expected findings

The oracle follows the known operating point without estimation lag. The adaptive
loop should exhibit finite tracking lag if it remains correctly classified; the
frozen receiver loses margin as levels move and may eventually make errors.
A small drift need not cause errors in any mode. If all BER values are zero,
quantify lag and margin instead of exaggerating a performance improvement.

## Minimal validation and logging

Before final runs: preserve ideal regression; verify Vpi and push-pull conventions,
transfer monotonicity, SI units, ADC rounding/headroom, oracle calculations,
threshold ties, adaptive selected-class updates, invalid-cycle hold, reset/freeze,
group ordering, and exact injected-error counts. Target portable SV for xrun.

Keep one run manifest with commit/branch, simulator/version, all physical
parameters, four reference levels, threshold rules, mu, PRBS seed, and window
boundaries. Log one compact record per 64-symbol group: symbol/time index, bias,
true/estimated levels and thresholds, per-class visits, guard/clipping events,
and per-mode error/bit increments. No random seeds/noise metadata are needed.
Use a bounded sample capture to verify static levels. Actual clipping is detected
at the ADC conversion; endpoint-code occupancy alone does not prove clipping.

Checker acquisition/validation words are excluded. During measurement its
reference runs independently even through errors. Clear counters without resetting
phase; pipeline-align clears/windows with received data. Separate transient and
steady-state counts and disclose the clean acquisition protocol. Neither PRBS
lock nor ADC clipping is silently repaired to improve results.

## Branches and implementation order

Use cumulative experiment branches with named result commits, not a copy of the
entire code for each receiver. Proposed stages:

1. Preserve/tag the verified ideal linear baseline; save current documentation
   changes before branching. Do not discard the working tree.
2. `experiment/mzm-static`: separate Vpi-based MZM module, characterization bench,
   logging, and oracle calculation. Deliver Figures 1/2 and finish feasibility gate.
3. `experiment/level-tracking`: extend the static branch with fixed/oracle/adaptive
   comparisons. Deliver Figure 3 and the three-receiver numeric results.
4. `experiment/bias-tracking`: extend with the one drift experiment. Deliver
   Figure 4 and pre/during/post results.

Share a small receiver interface and common samples. Use modules/experiment
benches to keep the design readable; do not scatter experiment-specific conditions
through the optical link. Every result records its exact commit and parameters.

## Presentation and report budget

Aim for four main figures, not a broad sweep collection:

- Figure 1: ideal-link architecture and reference numbers.
- Figure 2: transfer curves and static received levels/thresholds.
- Figure 3: static adaptive convergence plus compact three-mode results.
- Figure 4: bias drift, tracking error, and compact drift results.

Suggested eight-minute allocation: introduction/ideal link 1 minute; nonlinear
problem 1.5 minutes; oracle benchmark 1 minute; adaptive algorithm/convergence
2 minutes; drift 1.5 minutes; findings/limitations 1 minute. Rehearse to fit.

Target 8–9 report pages, leaving margin under the ten-page limit: introduction/
problem 1 page; system/MZM characterization 2 pages; correction algorithms
1–1.5 pages; static results 1.5–2 pages; drift results 1 page; conclusions and
references about 1 page. These allocations include the four figures.

Conclude with measured answers: fixed-reference error or margin loss, oracle
recovery, adaptive capture/convergence, and drift lag. State limitations clearly:
noise-free memoryless channel, ideal timing, finite ADC quantization, real-valued
estimates, clean checker acquisition, and no demonstrated reach/compliance.
Future work can add acquisition assistance, physical noise, complex-envelope
propagation, finite bandwidth/equalization, and fixed-point implementation.

## References and evidence discipline

Use `papers/lecture9_ee721_mzm_tx.pdf`, especially slides 3–4 and 8, for the MZM
transfer, push-pull convention, and illustrative silicon Vpi range. The lecture
values are context, not a measured device specification for this link.

Consult the existing `PhotonicsModels` component code for assumptions and future
correlation work. Its generic field-scaling modulator is not a physical MZM
transfer, and its IMDD square-root receiver is not the ADC path studied here.
No noise or fiber implementation is ported in this scope.

All plots need axis names/units, receiver labels, operating point, mu where
applicable, and the measured window. Caption anticipated findings as questions
until results exist. Keep the recorded ideal result separate from future MZM,
oracle, adaptive, and drift outcomes.
