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
