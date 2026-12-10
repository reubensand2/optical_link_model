# Ideal IMDD link model

`optical_link.sv` now instantiates the full ideal single-wavelength IMDD path:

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

## Timing and interface

- `clk_half_rate`: nominal 26.5625 GHz, with DAC updates on both edges.
- `clk_sample`: nominal 53.125 GHz; place its rising edges halfway between DAC
  updates. The bench uses 18.824 ps half-rate edge spacing and 9.412 ps sampling
  half periods, approximating the target rates at 1 fs precision.
- `clk_parallel`: TX word clock, nominal 830.078125 MHz.
- `rx_clk_parallel`: ADC-generated RX word clock, `clk_sample/64`, also nominal
  830.078125 MHz. The ADC publishes a group on its 64th sampling rising edge;
  the RX clock rises on the following sampling falling edge, giving the output
  bank half a sample period of setup time. It falls 32 sample periods later.
  Reset holds it low, and its first rising edge follows the first complete group.
- `rst`: active-low asynchronous reset; pulse low before operation.
- `adc_valid`: word availability, low until the first completed ADC group and
  high thereafter until reset. The sample bank changes once per parallel period.
- `recovered_valid`: a complete recovered word is available at the RX interface.
  Valid is measured in RX parallel cycles; continuous traffic keeps it high.
  Count words on `posedge rx_clk_parallel`, not on valid rising edges or sample edges.
- RX DSP, slicer, demapper, rate-matcher interfaces, and checker all use
  `rx_clk_parallel`. At successive RX rising edges: capture ADC word, slice,
  demap, then check. Registered stages consume the previous stage's prior value.
  The rate matcher remains a combinational bypass, with no asynchronous CDC.
- `check_en`: may remain high through startup. Invalid words are ignored and
  zero/unknown/nonmatching acquisition candidates are rejected. Low on an RX
  parallel edge clears the checker measurement and requires phase reacquisition.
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

The link bench enables the checker from startup, waits for validated lock,
clears counters for one RX parallel cycle, and measures 10,000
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
