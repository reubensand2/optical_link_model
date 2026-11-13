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
iverilog -g2012 -s tb_optical_link -o electrical_link.vvp -f optical_link.f
vvp electrical_link.vvp
```

Icarus and vvp run locally from `C:\iverilog\bin`, currently on PATH. The installed
Icarus version prints constant-select sensitivity notices but runs successfully.
For Xcelium (not yet verified on the server):

```text
xrun -64bit -sv -f optical_link.f -top tb_optical_link -R
```

The bench supplies clocks, reset, configuration, and controlled disturbances.
All link blocks are instantiated inside `optical_link`.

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

Sample 0 and recovered bit 0 are earliest in time. The checker's first enabled
valid word must be clean; it initializes phase and is excluded from counts.
Subsequent checks use an independent LFSR. `checker_ready` means phase acquired,
not independently proven lock. `global_error` and `bit_errors` hold the result
for the latest checked word. BER is the real-valued ratio of `error_count` to
`bit_count` when the denominator is nonzero.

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
