# Electrical link model

`optical_link.sv` now instantiates the full electrical path:

PRBS13 -> TX rate matcher -> PAM4 mapper -> TX DSP -> seven serializer lanes
-> DAC/driver -> VGA/CTLE -> ADC -> RX DSP -> slicer -> demapper -> RX rate matcher
-> PRBS13 checker.

The optical device, fiber, photodiode, and TIA are omitted. DAC voltage outputs
connect directly to the VGA/CTLE. Recovery uses real voltages, not a digital copy
of the transmitted samples. The old ADC/digital testbenches and temporary
deserializer have been replaced by one bench for the complete link.

## Run

From `C:\Users\reubs\research\optical_link_model` in PowerShell:

```powershell
iverilog -g2012 -s tb_electrical_link -o electrical_link.vvp -f tests/electrical_link.f
vvp electrical_link.vvp
```

Icarus and vvp run locally from `C:\iverilog\bin`, currently on PATH. The installed
Icarus version prints constant-select sensitivity notices but runs successfully.
For Xcelium (not yet verified on the server):

```text
xrun -64bit -sv -f tests/electrical_link.f -top tb_electrical_link -R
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

The full electrical test passed locally:

- 128,000 clean bits with zero errors.
- 100 receiver words with a 20 mV differential ADC-input offset, zero errors.
- One corrupted analog sample, exactly one recovered bit error.
- 71,680 DAC differential-voltage/common-mode checks.

Disturbances use test-only real-net overrides at ADC input nets. The normal path
includes VGA/CTLE. Test expectations use the default model parameters. This
verifies ideal electrical recovery, not optical performance or noisy-link BER.
