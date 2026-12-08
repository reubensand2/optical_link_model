# IMDD link model

`optical_link.sv` instantiates the single-wavelength IMDD path. On this branch the
optical device is the static nonlinear MZM; the other analog blocks remain ideal.
The stage-1 linear baseline belongs to the earlier linear-device revision.

PRBS13 -> TX rate matcher -> PAM4 mapper -> TX DSP -> seven serializer lanes
-> DAC/driver -> optical device -> fiber -> photodiode -> TIA -> VGA/CTLE -> ADC
-> RX DSP -> slicer -> demapper -> RX rate matcher
-> PRBS13 checker.

Recovery runs through the optical-power and photocurrent signals, not a digital
copy of transmitted samples. The established `tb_optical_link` name and file
list are retained, but the test now exercises the optical blocks too.

## Run

From `C:\Users\reubs\research\optical_link_model` in PowerShell:

```bash
iverilog -g2012 -s tb_optical_link -o optical_link.vvp -f optical_link.f
vvp optical_link.vvp
```

Icarus and vvp run locally from `C:\iverilog\bin`, currently on PATH. The installed
Icarus version prints constant-select sensitivity notices but runs successfully.
For Xcelium (not yet verified on the server):

```text
xrun -f optical_link.f
```

The bench supplies clocks, reset, configuration, and controlled disturbances.
All link blocks are instantiated inside `optical_link`.

## Save the stage-1 ideal baseline (2 kohm)

Use the separate `tb_ideal_characterization` bench for the agreed 2 kohm setup.
It explicitly sets the **top-level** `TIA_Z_T`, derives the linear midpoint
thresholds including ADC quantization, and verifies the measured levels against
the calculation. Changing only `receive/tia.sv`'s default does not change the
link: `optical_link` passes its own `TIA_Z_T` into that instance.

Expected at 2 kohm: ADC levels -25/-8/+8/+25, thresholds -16.5/0/+16.5,
ADC differential input extrema +/-0.7875 V, and minimum decision margin 8 LSB.
The original `tb_optical_link` / top-level defaults remain 5 kohm and -42/0/+42.
Threshold parameters are now real-valued so half-code midpoints are represented
directly; this is behavioral simulation, not a fixed-point hardware implementation.

On the xrun server, from the model root, run directly:

```bash
mkdir -p results/ideal_smoke_2k
xrun -64bit -sv -f tests/ideal_characterization.f -top tb_ideal_characterization +MEASURE_WORDS=1000000
```

One million 128-bit words means **128,000,000 compared bits**. All stage-1 results
go in `results/ideal_smoke_2k`, including the long server run. "Smoke" originally
described the short local check; it is just the folder name, not another model
or configuration. `summary.json` records the actual bit count. Rerunning replaces
the JSON/CSVs; use git commits to retain code and results you want to preserve.
After rerunning, regenerate the plot so it matches the new measurements.
No wrapper, source copies, or automatic git/simulator metadata capture is used.

The bench defaults to 10,000 words for a shorter run. `TEST_TIA_Z_T` is an
elaboration parameter, not a runtime plusarg. `MEASURE_WORDS` and `RESULTS_DIR`
are runtime plusargs. All four levels must remain distinct, with no bit errors,
ADC overrange, or optical clamping for this ideal baseline to pass.

Saved measurement files:

- `summary.json`: effective TIA/optical/ADC settings, measured levels, actual
  configured thresholds, spacings/margin, measurement bounds/counts, input
  voltage extrema, and overrange/clamp counts. The zero-error 95% upper limit
  assumes independent Bernoulli errors; this deterministic test does not establish
  a physical-link BER. At 128 million bits, that conventional limit is about 2.34e-8.
- `adc_histogram.csv`: counts for all 128 ADC codes over the measured words.
  Occupancy is not assumed to be exactly uniform.
- `levels.csv`: measured code/count for each level, alongside **calculated**
  driver voltage, optical power, photocurrent, and ADC-input voltage.

No waveform or per-symbol CSV is needed. Statistics are accumulated in memory
and written at the end. The characterization bench checks that the current ADC
group corresponds to each recovered word; this uses the existing short RX
pipeline and must be reviewed if that pipeline changes. ADC overrange means an
input outside representable code centers (with numerical tolerance), rather
than merely observing an endpoint code. Startup/acquisition words are excluded.

After simulation, generate the baseline plot on any machine with Python and
Matplotlib:

```text
python tests/plot_ideal_results.py results/ideal_smoke_2k
```

This writes `ideal_levels.png`; it reads SV results without resimulating the link.
The saved 2 kohm local check completed 128,000 bits with zero errors. The long
xrun run remains pending; the 5 kohm characterization results are not retained.

## Stage 2: characterize the MZM without PRBS lock

Use `tb_mzm_characterization`, not the stage-1 ideal bench. The link does not
require PRBS lock to operate: `check_en` controls only the checker. This bench
holds it low, skips 20 ADC groups for startup, and collects a fixed number of
64-sample groups directly from `adc_valid`. Incorrect slicer decisions therefore
cannot prevent completion. A watchdog still catches missing ADC activity.

From the model root on the xrun server:

```bash
mkdir -p results/mzm_static_2k
xrun -64bit -sv -f tests/mzm_characterization.f -top tb_mzm_characterization +MEASURE_GROUPS=1000
```

Defaults: Vpi=6 V, effective bias=-3 V, laser input=2 mW, TIA=2 kohm, no noise or
fiber loss. `MEASURE_GROUPS` defaults to 1000 (64,000 ADC samples). `RESULTS_DIR`
can override `results/mzm_static_2k`. Use a separate folder from the saved ideal
baseline; no wrapper or source copies are created.

The bench saves `summary.json`, `adc_histogram.csv`, and `levels.csv`. It compares
the observed four ADC levels against the MZM/photodiode/TIA/ADC calculation,
computes oracle midpoints from those measured levels, and reports spacings,
frozen-linear/oracle decision margins, voltage/power extrema, ADC overrange, and
optical-power bounds. It does not assert that decoded bits are correct and does
not apply the old linear-level expectations. Unknown samples, missing/distinct
level failures, overrange, or incorrect calculated-versus-measured levels still
fail the characterization.

Calculated values for the default configuration: levels
-44/-17/+17/+44, spacings 27/34/27 LSB, oracle midpoints -30.5/0/+30.5,
frozen-linear minimum margin -0.5 LSB, and oracle minimum margin 13.5 LSB.
The JSON explicitly records `ber_measured: false` and `ber: null`; disabled
checker counters must not be interpreted as zero BER. Stage 3 will introduce
controlled checker acquisition before measuring the three receiver cases.
To plot the characterization against the saved linear reference:

```text
python tests/plot_ideal_results.py results/mzm_static_2k --reference results/ideal_smoke_2k
```

The user confirmed that the stage-2 characterization works and agrees between
xrun and Icarus. Its plotter also supports overlaying the saved linear reference.

## Stage 3a: frozen linear thresholds with the static MZM

This measures initial calibration mismatch. The static MZM is unchanged for the
entire run; only the slicer thresholds change. Use the separate BER bench:

```bash
mkdir -p results/mzm_frozen_linear_2k
xrun -64bit -sv -f tests/mzm_frozen_ber.f -top tb_mzm_frozen_ber +MEASURE_WORDS=1000000
```

One million recovered words means 128 million compared bits. Omit the plusarg
for the shorter default of 10,000 words (1.28 million bits). `RESULTS_DIR` can
override the output folder. No wrapper is required.

Protocol:

1. Set the runtime slicer thresholds to the calculated static-MZM oracle
   midpoints (-30.5/0/+30.5 for the agreed settings), settle for startup, and
   acquire validated PRBS lock.
2. Keep `check_en` high. Assert `check_clear_counts` and switch to the frozen
   linear thresholds (-16.5/0/+16.5) on a falling sample-clock edge.
3. Carry a one-bit mode marker through the slicer/demapper valid enables. Just
   before the checker consumes the first fully frozen-threshold word, release
   counter clear. All measured words therefore use the frozen thresholds.
4. Count the requested words. No reset, reseeding, or reacquisition occurs after
   lock; received errors cannot change the checker's independent reference.

`summary.json` records the acquisition and measurement thresholds, effective
MZM/TIA settings, switch/measurement times, compared bits, errors, and BER.
`level_errors.csv` records each true noiseless level's sample count, frozen
decision, bit-error cost, and measured errors. The checker remains the BER
reference; a separate static-level calculation verifies its error mask and
total count. This is not a transmitted-data queue or an adaptive update.

Expect roughly 25% BER for these settings: both inner levels (+/-17) cross the
frozen +/-16.5 boundaries and suffer one Gray-label bit error. The exact rate
uses the actual PRBS class frequencies, not an assumed uniform count. Nonzero
BER is the expected result, not a test failure. Bad alignment, unknown samples,
unexpected ADC levels, lost lock, or disagreeing error predictions still fail.

Runtime threshold ports were added to `optical_link` and `rx_slicer`.
`RX_USE_EXTERNAL_THRESHOLDS` defaults to zero, preserving the earlier benches'
parameter-based slicing. Those benches tie the unused inputs to zero; the new
bench enables them. MZM, ADC, and PRBS-checker behavior is unchanged.

This bench measures the frozen case only. Oracle thresholds are used for
acquisition, not counted as a separate oracle BER result. The characterization
plotter is unchanged and does not accept this BER-summary schema. No link
simulation was run for this stage-3 edit; user confirmation is pending.

## Stage 3c: adaptive levels and midpoint thresholds

The user confirmed that the frozen-threshold experiment works on xrun and
Icarus. The new adaptive bench uses the same oracle-acquisition and word-marker
protocol, then enables decision-directed tracking from the **linear** levels
-25/-8/+8/+25. Oracle acquisition does not update those estimates.

```bash
mkdir -p results/mzm_adaptive_2k
xrun -64bit -sv -f tests/mzm_adaptive_ber.f -top tb_mzm_adaptive_ber +MEASURE_WORDS=1000000
```

Defaults are 1024 settling words (65,536 adaptive symbols), then 10,000 measured
words (1.28 million bits). The example overrides only the measured window to
128 million bits. `SETTLE_WORDS`, `MEASURE_WORDS`, `TRACE_WORDS`, and `RESULTS_DIR`
are runtime plusargs. `SETTLE_WORDS=0` counts convergence errors directly in the
measurement window. Adaptation remains active throughout both windows. Counter
clearing between windows occurs in a gap with no valid word, so no adaptive
samples are discarded and checker phase remains intact.

For each known sample x, the slicer decides class k from the current midpoints,
then updates only `L[k] += mu*(x-L[k])`. The next sample uses the new midpoints.
All 64 samples are processed in temporal order, with temporary state committed
once per group. The loop receives no transmitted labels or oracle levels.
`TEST_MU` is an elaboration parameter, initially 1/64; change it to compare 1/16
and 1/256. `RX_ENABLE_ADAPTATION` defaults to false for older benches.

Runtime controls: `rx_adapt_enable` selects the tracked midpoints and enables
updates; `rx_adapt_freeze` holds those estimates while continuing to slice with
them. When adaptation is disabled, external/parameter slicing works as before.
Global reset initializes the levels and diagnostic counts. Acquisition uses
external oracle thresholds with adaptation disabled, not a global reset later.
Updates that would put adjacent estimates less than 1 LSB apart are rejected and
counted; estimates are never sorted. Unknown samples yield unknown decisions and
skip updates. Unvisited classes retain their estimates. Class visits count
decisions while in adaptive mode, including when estimates are frozen.

Saved output is `summary.json`, `level_errors.csv`, and `convergence.csv`.
The trace contains initial state and end-of-group estimates/midpoints/error.
`TRACE_WORDS=0` (the default) records every group; a positive value records only
the first requested groups plus a final row if the run is longer. Use a positive
limit for long BER runs to reduce CSV size. Its `window_bits/errors`
columns reset between settling and measurement; `adaptive_symbols` and estimator
visit counts continue. All states are end-of-group, not per-sample thresholds.

Plot the three thresholds against elapsed time, with known-level midpoint
references, showing the first 50 ns to make startup convergence visible:

```sh
python tests/plot_adaptive_thresholds.py results/mzm_adaptive_2k
```

This saves `threshold_convergence.png` and `.svg` in that results directory.
Use `--end-ns 30` to choose a different interval, or `--full-range` for the
entire recorded duration. The saved trace and simulation are unchanged.
The existing characterization plotter is unchanged; this is a separate trace format.

Summary metrics include transient and steady-state BER, final threshold RMSE,
class visits, and spacing-guard events. Convergence is threshold RMSE below 5%
of the true minimum spacing for four consecutive groups. `convergence_symbols`
is the end of the first qualifying group; `convergence_confirmed_symbols` is the
end of the fourth. Convert symbols to ns using 18.824 ps/symbol. Failure to
converge or nonzero BER is a result, not a measurement-integrity failure. The
bench verifies the checker mask against noiseless true labels but does not feed
that information into the tracker. No compilation or simulation was run for
this adaptive edit; the user will validate it.

## Stage 4: maintaining calibration under MZM bias drift

The user confirmed the adaptive static experiment on both platforms. For drift,
the frozen receiver starts from the calibrated MZM midpoints (approximately
-30.5/0/+30.5), NOT the frozen linear thresholds -16.5/0/+16.5.

```bash
mkdir -p results/mzm_bias_drift_2k
xrun -64bit -sv -f tests/mzm_bias_drift.f -top tb_mzm_bias_drift +NOISE_SIGMA_LSB=0 +RESULTS_DIR=results/mzm_bias_drift_2k
```

The bench has one optical link/ADC. Its DSP sample groups feed three receivers:
`frozen_mzm`, `oracle`, and `adaptive`. After oracle PRBS acquisition, both level
trackers calibrate at nominal bias from the linear initialization. The bench
requires their level errors to be below 1e-6 LSB before starting the experiment.
It then sets `adapt_freeze=1` only on the frozen receiver, leaving adaptive mode
selected; its learned static calibration must remain exactly unchanged thereafter.
The oracle uses the true quantized levels at each sampled bias. No oracle levels
enter either tracker's update.

Defaults: 1024 calibration words (excluded), 64 pre-drift words, 1024 ramp words,
and 256 post-drift words. The measurement is 172,032 bits per receiver, over
identical windows. The effective bias ramps from -3 V to -2.4 V: a +0.6 V offset,
equivalent to +0.314159 rad at Vpi=6 V, over 65,536 symbols (about 1.234 us).
This is an accelerated drift experiment, not a measured thermal time constant.

Runtime plusargs: `CALIBRATE_WORDS`, `PRE_WORDS`, `RAMP_WORDS`, `POST_WORDS`,
`DRIFT_DELTA_V`, and `RESULTS_DIR`. For example, `+RAMP_WORDS=256` makes the same
offset ramp four times faster. All phase lengths must be positive. `TEST_MU`
remains an elaboration parameter. Bias changes only between ADC groups and
stays constant within each 64-sample group. The bench checks monotonicity,
distinct quantized levels, and calculated headroom throughout the ramp.

The runtime MZM input is `bias_offset_v`, passed through `optical_link` as
`mzm_bias_offset_v`, and added to the static `V_BIAS`. Earlier benches explicitly
tie it to zero. The oracle thresholds and experiment phase markers are delayed
with the sampled data through the RX pipeline; they are not computed from the
new analog bias while an old group is being sliced. All three checkers acquire
once; counter clearing excludes startup/calibration while reference phase keeps
advancing. No counters are reset during the measured pre/ramp/post phases.

Outputs: `summary.json` and `tracking.csv` in `results/mzm_bias_drift_2k`. Summary
includes frozen thresholds, per-receiver total and pre/ramp/post BER, threshold
RMSE/peak error, and adaptive post-ramp recovery. Recovery uses 5% of the final
minimum spacing for four consecutive groups; symbol counts are relative to the
start of the post-ramp hold. A null value means the criterion was not confirmed.
The CSV has phase 0/1/2 (pre/ramp/post), bias, true ADC levels, all three sets of
thresholds, end-of-group errors, and per-word/cumulative bit errors. It records
one row per measured group (1344 rows for the default run).

Calculated endpoint levels are approximately -34/-2/+31/+50, with current oracle
midpoints -18/+14.5/+40.5. A frozen +30.5 boundary should eventually misclassify
the +31 inner level; adaptive/oracle behavior will be measured, not assumed.
The bench checks each PRBS error mask against the sampled TX labels. With noise
disabled, oracle errors indicate a modeling/alignment problem and fail the run;
with noise enabled, they are allowed. The user reported 5109 frozen errors / 172032 bits, and zero
oracle/adaptive errors, in the noiseless experiment.

### One simple noisy comparison

Keep the noiseless result as the clean tracking demonstration, and add only one
equivalent Gaussian receiver-noise case. No SNR sweep or physical noise models
are needed. Run the same bench:

```bash
mkdir -p results/mzm_bias_drift_noise_2k
xrun -64bit -sv -f tests/mzm_bias_drift.f -top tb_mzm_bias_drift +NOISE_SIGMA_LSB=3 +NOISE_SEED=20261205
```

The bench now defaults to this noisy result directory and sigma=3 ADC LSB RMS
(0.09375 V differential at the ADC input). `NOISE_SIGMA_LSB=0` disables noise;
the explicit clean command above retains the earlier folder. `RESULTS_DIR` can
override either. The seed is repeatable within a simulator; RNG implementations
may produce different exact noise sequences on different platforms.

Noise is generated once per sample before the ADC and shared by all three
receivers. It is added symmetrically to the differential voltages, preserving
common mode. Acquisition/calibration remain noiseless; noise is enabled for all
measured pre/ramp/post groups. This is a controlled background-operation test,
not a noisy-startup study. It is equivalent sampled voltage noise, not a full
laser-RIN, shot-noise, or TIA thermal-noise implementation.

Noisy ADC codes cannot identify their true transmitted classes. For verification
only, the bench now samples the TX DAC word at each ADC edge and publishes those
64 labels with the matching ADC group. They check the PRBS error masks but never
enter the slicer updates. No transmitted-data queue or noisy level clustering is
added. Oracle errors are allowed with noise; the known-noiseless midpoint rule
is retained as the benchmark, not claimed as globally BER-optimal with noise.

The same summary/trace format is retained with additional summary fields for
noise sigma/seed, measured noise mean/RMS/std, and ADC overrange count. Measured
noise statistics exclude acquisition/calibration. Finite random samples may
still give zero errors; report counts and avoid promising a nonzero BER floor.
Keep the presentation to the existing tracking figure and a short BER comparison.
No compilation or simulation was run for the noise edit.

## Timing and interface

- `clk_half_rate`: nominal 26.5625 GHz, with DAC updates on both edges.
- `clk_sample`: nominal 53.125 GHz; place its rising edges halfway between DAC
  updates. The bench uses 18.824 ps half-rate edge spacing and 9.412 ps sampling
  half periods, approximating the target rates at 1 fs precision.
- `clk_parallel`: TX word clock, nominal 830.078125 MHz.
- `rst`: active-low asynchronous reset; pulse low before operation.
- `adc_valid`: marks publication of 64 ADC samples, for one sampling-clock cycle.
- `recovered_valid`: marks a complete recovered word after the RX rate matcher.
  This replaces the old `rx_clk_parallel` port; it is a valid strobe, not a clock.
- RX processing and the checker use `clk_sample`, with valid signals enabling
  one operation per word. This ideal-model scheduling does not require hardware
  parallel DSP to operate at the sampling frequency.
- `check_en`: keep low through startup. Low on a sampling edge clears the checker
  measurement and requires phase reacquisition.
- `check_clear_counts`: synchronous clear of counters and last error results,
  without losing phase or acquisition progress. If asserted on a valid-word edge,
  that word advances the reference but is excluded from measurement.

Sample 0 and recovered bit 0 are earliest in time. Acquisition uses the first 13
bits of a candidate word as a nonzero PRBS state, then validates the remaining
115 bits and subsequent words against an independent LFSR. All validation bits
must match; unknown bits or a mismatch discard the candidate, and acquisition
retries on the next valid word. Invalid cycles do not advance state.

`CHECK_ACQUIRE_WORDS` (top level) / `ACQUIRE_WORDS` (checker) selects the number
of consecutive matching words, including the candidate word; minimum 1, default
3. The default validates 371 bits after the seed. `checker_ready` asserts after
the final validation word. All acquisition words are excluded from BER; counting
starts with the next valid word. Lock is validated agreement, not a guarantee
against false acquisition under arbitrary corruption.

Once locked, received errors never modify the reference or trigger automatic
reacquisition. A bit slip requires explicitly lowering `check_en` or resetting;
`checker_ready` remains asserted until then. `global_error` and `bit_errors` hold
the latest measured word's result. Unknown measured bits count individually as
errors. BER is `error_count / bit_count` when the denominator is nonzero.

The link bench waits for validated lock, clears counters, and measures 10,000
words (1,280,000 bits). The watchdog also bounds acquisition time. This measures
post-acquisition BER; startup errors are not included.

## Directed checker test

From the model root, run on the server with Xcelium:

```text
xrun -64bit -sv -f tests/prbs13_checker.f -top tb_prbs13_checker
```

Optional local Icarus check:

```text
iverilog -g2012 -s tb_prbs13_checker -o checker_test.vvp -f tests/prbs13_checker.f
vvp checker_test.vvp
```

The test rejects zero/unknown data, corrupted seeds, and failed validation; checks
retry and acquisition length; verifies exact single/burst/unknown-bit error
counts; and exercises valid gaps, counter clears, disable, and reset. The testbench
parameter `ACQUIRE_WORDS` can also be overridden to exercise one-word acquisition.

## Scaling

The TX mapper produces -3/-1/+1/+3. `DSP_GAIN` defaults to 21 at seven DAC bits,
producing -63/-21/+21/+63; the TX DSP saturates instead of wrapping.
The clockless DAC uses `v_diff = signed_code * V_FS_DIFF / 2**B_DAC`, with
`v_p = V_CM + v_diff/2` and `v_n = V_CM - v_diff/2`.
Default `V_FS_DIFF=4 V` gives 3.9375 Vpp differential. `V_CM=1 V` is illustrative,
not a device specification.

`B_ADC` and `ADC_FS_DIFF` are independent ADC parameters (defaults 7 and 4 V).
The ADC rounds to nearest, ties away from zero, saturates, and publishes a whole
64-sample group while retaining a private buffer for the next group.
`B_DSP` defaults to 12 and must be >= B_ADC; the RX bypass preserves ADC code units.
`RX_THRESH_LOW/MID/HIGH` default to -42/0/+42. Adjust them if TX amplitude, ADC
resolution/range, or DSP scaling changes. Exact ties select the upper region.
The slicer produces -3/-1/+1/+3, which demap to Gray labels 00/01/11/10.

FIR inputs are currently unused. VGA/CTLE is a unity-gain voltage bypass; rate
matchers have no storage or clock-domain crossing. Noise, jitter, bandwidth,
load effects, and internal SAR conversion timing are not modeled yet.

## Verification

The full ideal IMDD test passed locally:

- 128,000 clean bits with zero errors.
- 100 receiver words with a 20 mV differential ADC-input offset, zero errors.
- One corrupted analog sample, exactly one recovered bit error.
- 71,680 DAC differential-voltage/common-mode checks.
- Modulator power, lossless fiber power, photodiode current, and TIA differential
  voltage/common-mode checks on those same observation events.

Disturbances use test-only real-net overrides at ADC input nets. The normal path
includes VGA/CTLE. Test expectations use the default model parameters. This
verifies ideal link recovery, not realistic optical performance or noisy-link BER.

## Ideal optical equations

All four new modules are clockless and use real values in SI units. The optical
interface is power in watts; it does not yet represent optical field or phase.

- `transmit/optical_device.sv`: `P_out = P_BIAS + K_W_PER_V * (v_p-v_n)`, clamped
  to zero and `P_LASER`. Defaults are 1 mW bias, 0.25 mW/V slope, and 2 mW maximum
  available power. This is an ideal linear intensity transfer, not an MZM cosine
  transfer. No extra symbol mapping is performed here.
- `fiber.sv`: `P_out = P_in * 10**(-LOSS_DB/10)`. Default total loss is zero.
  There is no propagation delay, dispersion, or polarization behavior yet.
- `receive/photodiode.sv`: `I_out = RESPONSIVITY * P_in + I_DARK`. Defaults are
  0.8 A/W and zero dark current. No shot noise, saturation, or bandwidth limit.
- `receive/tia.sv`: `v_diff = Z_T * (I_in-I_BIAS)`, then symmetric outputs around
  `V_CM`. Defaults are 5 kohm, 0.8 mA fixed current subtraction, and 1 V common mode.

Top-level optical parameters are `OPTICAL_P_BIAS`, `OPTICAL_K_W_PER_V`,
`LASER_POWER`, `FIBER_LOSS_DB`, `PD_RESPONSIVITY`, `PD_I_DARK`, `TIA_Z_T`,
`TIA_I_BIAS`, and `TIA_V_CM`. These illustrative values are not device data.
The default signal gain is `0.00025 * 0.8 * 5000 = 1 V/V`, and the nominal DC
photocurrent is `0.001 * 0.8 = 0.0008 A`, exactly canceled by the TIA reference.
For example, +1 V at the driver becomes 1.25 mW, then 1 mA, then +1 V at the TIA.
The clipping bounds are inactive for the default PAM4 drive levels.

TIA bias and gain do not automatically track fiber loss or other parameter
changes. Such changes can shift the ADC levels and require receiver adjustment.
