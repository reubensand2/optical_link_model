# Full digital link test

`optical_link` connects PRBS13 -> rate-match bypass -> PAM4 mapper -> DSP bypass
-> seven serializer lanes -> seven deserializer lanes -> PAM4 demapper -> PRBS13
checker. The analog/optical path and ADC are temporarily bypassed.

Run locally from `C:\Users\reubs\research\optical_link_model` in PowerShell:

```powershell
iverilog -g2012 -s tb_digital_link -o digital_link.vvp -f tests/digital_link.f
vvp digital_link.vvp
```

Icarus is installed at `C:\iverilog\bin\iverilog.exe`; `vvp.exe` is in the same
directory. Both executables are currently on PATH. No remote server is needed.
Icarus may print constant-select sensitivity notices; this version still
elaborates and runs the test.

For later testing on the Xcelium server (not yet run there):

```text
xrun -64bit -sv -f tests/digital_link.f -top tb_digital_link -R
```

The explicit file list excludes the duplicate `receive/symbol_mapper.sv` module.

The test pulses active-low asynchronous `rst`, waits 20 parallel cycles for the
pipeline to fill, and asserts `check_en`. The first enabled word acquires phase;
it must be clean and is excluded from counting. The checker then checks 128,000
bits and requires zero errors. Finally, the test changes one serialized sample
to a Gray-adjacent PAM4 level and requires exactly one bit error. Both checks
passed locally with Icarus.

The clock models 26.5625 GHz half rate (53.125 GS/s), with a nominal 830.078125 MHz
parallel clock. The 1 fs time precision rounds edge times slightly. TX and RX
use separate, phase-aligned divider chains. This ideal digital test does not
establish analog bandwidth, clock-recovery performance, or Xcelium support.

Top-level signals:

- `rst`: active low; pulse low before operation.
- `check_en`: hold low through startup. Low on an RX word edge clears the
  measurement; assert again for phase reacquisition.
- `clk_parallel`: TX word clock; `rx_clk_parallel`: RX word/checker clock.
- `serial_data_out`: complete signed seven-bit sample, not a serial bit stream.
- `samples[0]` and `recovered_bits[0]`: earliest sample/bit in each recovered word.
- `checker_ready`: phase acquired, not independently verified lock.
- `global_error` and `bit_errors`: result for the latest checked word.
- `error_count` and `bit_count`: cumulative counts. BER is their real-valued ratio
  when `bit_count` is nonzero. `global_error` is not sticky.
