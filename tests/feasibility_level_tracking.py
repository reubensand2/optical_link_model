"""Noiseless MZM/level-tracker feasibility mock; no SV files are modified.

Run from the model root: python tests/feasibility_level_tracking.py
Matches the SV PRBS recurrence, Gray mapping, DAC scaling, ADC rounding/clamps,
and upper-region threshold ties. Omits pipeline timing and PRBS acquisition;
uses the known generated bits exclusively to score decisions, never to adapt.
"""
import csv
import json
import math
import subprocess
from pathlib import Path

import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "results" / "feasibility"
PAM = (-3, -1, 1, 3)
GRAY = (0, 1, 3, 2)
INITIAL_SEED = 0x1fff
MU = 1 / 64
LSB = 4 / 128


def prbs_classes(count):
    state = INITIAL_SEED
    result = []
    for _ in range(count):
        bits = []
        for _ in range(2):
            bits.append(state & 1)
            feedback = ((state >> 12) ^ (state >> 2) ^ (state >> 1) ^ state) & 1
            state = (feedback << 12) | (state >> 1)
        result.append(GRAY.index((bits[0] << 1) | bits[1]))
    return result


def quantize(value):
    code = value / LSB
    rounded = math.floor(code + .5) if code >= 0 else math.ceil(code - .5)
    return min(63, max(-64, rounded))


def midpoint(levels):
    return [(levels[j] + levels[j + 1]) / 2 for j in range(3)]


def decide(value, thresholds):
    return (0 if value < thresholds[0] else 1 if value < thresholds[1]
            else 2 if value < thresholds[2] else 3)


def configuration(name, dac_fs=4., tia=5000., match="original", vpi=6.5):
    drive = [21 * symbol * dac_fs / 128 for symbol in PAM]
    # Original laser = 2 mW. Matched cases isolate curvature by matching
    # either small-signal slope or the nominal outer span to the linear device.
    amplitude = (.001 if match == "original" else .00025 * vpi / math.pi
                 if match == "slope" else .00025 * drive[-1] /
                 math.sin(math.pi * drive[-1] / vpi))
    return dict(name=name, dac_fs=dac_fs, tia=tia, match=match, vpi=vpi,
                laser_w=2 * amplitude, bias_current=.8 * amplitude,
                linear_power_bias=amplitude, drive=drive)


def linear_levels(config):
    # Identical PD/TIA/DAC/ADC settings for linear and MZM in each configuration.
    return [quantize(config["tia"] * .8 * .00025 * voltage)
            for voltage in config["drive"]]


def mzm_levels(config, phase_offset):
    phases = [-math.pi / 2 + phase_offset + math.pi * voltage / config["vpi"]
              for voltage in config["drive"]]
    powers = [config["laser_w"] / 2 * (1 + math.cos(phase)) for phase in phases]
    volts = [config["tia"] * (.8 * power - config["bias_current"])
             for power in powers]
    codes = [quantize(voltage) for voltage in volts]
    # Conservative headroom flag: any sample outside representable code centers.
    # Exact endpoint centers are allowed. No clipped case supports a conclusion.
    clipped = any(v / LSB < -64 - 1e-9 or v / LSB > 63 + 1e-9 for v in volts)
    monotonic = -math.pi <= phases[0] < phases[-1] <= 0
    distinct = all(codes[j] < codes[j + 1] for j in range(3))
    return codes, not clipped and monotonic and distinct, clipped


def run_static(config, phase, classes, settle, mu=MU, trace=False):
    true, valid, clipped = mzm_levels(config, phase)
    initial = linear_levels(config)
    fixed = midpoint(initial)
    oracle = midpoint(true)
    estimates = [float(v) for v in initial]
    errors = [0, 0, 0]
    transient = [0, 0, 0]
    visits = [0] * 4
    guards = 0
    history = []
    for n, actual in enumerate(classes):
        sample = true[actual]
        thresholds = midpoint(estimates)
        choices = (decide(sample, fixed), decide(sample, oracle),
                   decide(sample, thresholds))
        target = transient if n < settle else errors
        for mode, chosen in enumerate(choices):
            target[mode] += (GRAY[actual] ^ GRAY[chosen]).bit_count()
        chosen = choices[2]
        visits[chosen] += 1
        updated = estimates[chosen] + mu * (sample - estimates[chosen])
        if ((chosen == 0 or updated - estimates[chosen - 1] >= 1) and
                (chosen == 3 or estimates[chosen + 1] - updated >= 1)):
            estimates[chosen] = updated
        else:
            guards += 1
        if trace and n % 64 == 63:
            history.append([n + 1, *estimates, *midpoint(estimates)])
    bits = 2 * (len(classes) - settle)
    rmse = math.sqrt(sum((a - b)**2 for a, b in zip(midpoint(estimates), oracle)) / 3)
    row = dict(profile=config["name"], vpi=config["vpi"], phase_rad=phase,
               valid=valid, clipped=clipped, linear_levels=initial, true_levels=true,
               fixed_thresholds=fixed, oracle_thresholds=oracle,
               fixed_errors=errors[0], oracle_errors=errors[1], adaptive_errors=errors[2],
               bits=bits, fixed_ber=errors[0]/bits, oracle_ber=errors[1]/bits,
               adaptive_ber=errors[2]/bits, adaptive_transient_errors=transient[2],
               transient_bits=2*settle, final_estimates=estimates,
               threshold_rmse_lsb=rmse, visits=visits, guards=guards,
               captured=all(abs(a-b) < .1 for a,b in zip(estimates,true)))
    return row, history


def run_drift(config, classes, initial_phase=0., final_phase=.3):
    initial, valid, _ = mzm_levels(config, initial_phase)
    assert valid
    # Warm start after actual decision-directed convergence, not truth seeding.
    estimates = [float(v) for v in linear_levels(config)]
    warmup = 8192
    for actual in classes[:warmup]:
        sample = initial[actual]
        chosen = decide(sample, midpoint(estimates))
        estimates[chosen] += MU * (sample - estimates[chosen])
    assert all(abs(a-b) < .1 for a,b in zip(estimates,initial))
    classes = classes[warmup:]
    frozen = midpoint(initial)
    errors = [0, 0, 0]
    history = []
    peak = 0.
    for n, actual in enumerate(classes):
        fraction = min(1., max(0., (n - 4096) / 32768))
        phase = initial_phase + (final_phase - initial_phase) * fraction
        true, valid, _ = mzm_levels(config, phase)
        if not valid:
            raise AssertionError("Invalid drift condition")
        oracle = midpoint(true)
        sample = true[actual]
        choices = (decide(sample, frozen), decide(sample, oracle),
                   decide(sample, midpoint(estimates)))
        for mode, chosen in enumerate(choices):
            errors[mode] += (GRAY[actual] ^ GRAY[chosen]).bit_count()
        chosen = choices[2]
        updated = estimates[chosen] + MU * (sample - estimates[chosen])
        assert ((chosen == 0 or updated-estimates[chosen-1] >= 1) and
                (chosen == 3 or estimates[chosen+1]-updated >= 1))
        estimates[chosen] = updated
        thresholds = midpoint(estimates)
        error = math.sqrt(sum((a-b)**2 for a,b in zip(thresholds,oracle))/3)
        peak = max(peak, error)
        if n % 64 == 63:
            history.append([n+1, phase, *thresholds, *oracle, *errors, error])
    return dict(profile=config["name"], phase_start=initial_phase,
                phase_end=final_phase, bits=2*len(classes), errors=errors,
                ber=[v/(2*len(classes)) for v in errors],
                peak_threshold_rmse_lsb=peak, warmup_symbols=warmup,
                initialization="linear levels, then decision-directed nominal warmup"), history


def write_csv(path, rows):
    with path.open("w", newline="", encoding="utf8") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    classes = prbs_classes(32768)
    # Checks use analytic consequences, not the tracker implementation.
    assert quantize(.5*LSB) == 1 and quantize(-.5*LSB) == -1
    assert quantize(3) == 63 and quantize(-3) == -64
    assert decide(0, [-42, 0, 42]) == 2
    period = prbs_classes(8191)
    assert [period.count(k) for k in range(4)] == [2047, 2048, 2048, 2048]
    original = configuration("original", tia=5000.)
    assert linear_levels(original) == [-63,-21,21,63]

    rows = []
    for vpi in (6., 6.5, 7., 10., 15.462526341887264, 20.):
        configs = [configuration("original", vpi=vpi),
                   configuration("headroom", tia=2000., vpi=vpi),
                   configuration("slope_matched", tia=3000., match="slope", vpi=vpi),
                   configuration("outer_matched", tia=3000., match="outer", vpi=vpi)]
        for config in configs:
            for phase in np.linspace(-.4, .4, 33):
                levels, valid, clipped = mzm_levels(config, float(phase))
                if not valid:
                    rows.append(dict(profile=config["name"], vpi=vpi,
                                     phase_rad=float(phase), valid=False, clipped=clipped,
                                     true_levels=levels))
                    continue
                row, _ = run_static(config, float(phase), classes[:16384], 8192)
                rows.append(row)
    fields = list(dict.fromkeys(k for row in rows for k in row))
    write_csv(OUT/"static_sweep.csv", [{k:r.get(k, "") for k in fields} for r in rows])

    # Predeclared representative controls plus one valid nonzero-BER/capture case.
    specs = [
        ("Original settings: check clipping", original, 0.),
        ("Curvature only: matched outer span", configuration("outer_matched", tia=3000., match="outer"), 0.),
        ("Compression: capture failure", configuration("headroom", tia=2000., vpi=20.), 0.),
    ]
    successes = [r for r in rows if r["valid"] and r["fixed_errors"] > 0
                 and r["adaptive_errors"] == 0 and r["captured"]]
    if successes:
        # Prefer silicon-range Vpi and zero bias offset; selection is disclosed.
        selected = min(successes, key=lambda r: (r["vpi"] > 7, abs(r["phase_rad"]), abs(r["vpi"]-6.5)))
        cfg = configuration(selected["profile"], tia={"headroom":2000.,"original":5000.}.get(selected["profile"],3000.),
                            match={"slope_matched":"slope", "outer_matched":"outer"}.get(selected["profile"],"original"),
                            vpi=selected["vpi"])
        specs.append(("Static correction: sweep-selected case", cfg, selected["phase_rad"]))

    representatives = []
    figure, axes = plt.subplots(len(specs), 2, figsize=(11, 3*len(specs)), squeeze=False)
    for index, (title, config, phase) in enumerate(specs):
        row, history = run_static(config, phase, classes, 16384, trace=True)
        row["title"] = title
        row["config"] = config
        representatives.append(row)
        h = np.asarray(history)
        ax = axes[index,0]
        ax.scatter(range(4), row["linear_levels"], label="Linear reference", marker="x", color="0.4")
        ax.scatter(range(4), row["true_levels"], label="MZM ADC levels", color="tab:blue")
        for j,t in enumerate(row["fixed_thresholds"]):
            ax.axhline(t, color="0.5", linestyle=":", label="Frozen thresholds" if j==0 else None)
        ax.set(xticks=range(4), xlabel="True PAM4 level index", ylabel="ADC code", title=title)
        ax.legend(fontsize=8)
        ax = axes[index,1]
        for k in range(4):
            ax.plot(h[:,0],h[:,1+k],label=f"Estimate {k}")
            ax.axhline(row["true_levels"][k],color="0.5",linestyle=":",linewidth=.7)
        ax.set(xlabel="Symbol index", ylabel="Level estimate (ADC code)",
               title=f"Fixed/adaptive BER: {row['fixed_ber']:.4g} / {row['adaptive_ber']:.4g}; valid={row['valid']}")
        ax.legend(ncol=2,fontsize=8)
        write_csv(OUT/f"static_trace_{index}.csv", [dict(zip(
            ["symbols",*[f"estimate_{k}" for k in range(4)],*[f"threshold_{k}" for k in range(3)]],hrow)) for hrow in history])
    figure.suptitle("Noiseless feasibility mock: PRBS13, mu=1/64; dotted lines are references",fontsize=12)
    figure.tight_layout(rect=(0,0,1,.97))
    figure.savefig(OUT/"static_cases.png",dpi=160)
    plt.close(figure)

    drift_cfg = configuration("slope_matched", tia=3000., match="slope")
    drift, history = run_drift(drift_cfg, prbs_classes(49152 + 8192))
    h = np.asarray(history)
    write_csv(OUT/"drift_trace.csv", [dict(zip(
        ["symbols","phase_rad",*[f"adaptive_threshold_{k}" for k in range(3)],
         *[f"oracle_threshold_{k}" for k in range(3)],"fixed_errors","oracle_errors","adaptive_errors","threshold_rmse"],r)) for r in history])
    figure, axes = plt.subplots(3,1,figsize=(9,8),sharex=True)
    axes[0].plot(h[:,0],h[:,1],color="0.2")
    axes[0].set(ylabel="Bias offset (rad)",title="Noiseless warm-start bias tracking: slope-matched MZM, Vpi=6.5 V")
    for k in range(3):
        axes[1].plot(h[:,0],h[:,2+k],label=f"Adaptive T{k}")
        axes[1].plot(h[:,0],h[:,5+k],color="0.4",linestyle="--",linewidth=.8,label="Oracle" if k==0 else None)
    axes[1].set(ylabel="Threshold (ADC code)")
    axes[1].legend(ncol=4,fontsize=8)
    for k,label in enumerate(["Frozen nominal MZM", "Oracle", "Adaptive"]):
        axes[2].plot(h[:,0],h[:,8+k],label=label)
    axes[2].set(xlabel="Symbol index",ylabel="Cumulative bit errors")
    axes[2].legend(fontsize=8)
    figure.tight_layout()
    figure.savefig(OUT/"bias_tracking.png",dpi=160)
    plt.close(figure)

    valid = [r for r in rows if r["valid"]]
    summary = dict(mock_only=True, noise=False, mu=MU, seed=INITIAL_SEED,
                   git_commit=subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip(),
                   sweep_points=len(rows), valid_points=len(valid),
                   fixed_error_points=sum(r["fixed_errors"]>0 for r in valid),
                   adaptive_recovers_fixed_error_points=len(successes),
                   oracle_error_points=sum(r["oracle_errors"]>0 for r in valid),
                   representatives=representatives,drift=drift)
    (OUT/"summary.json").write_text(json.dumps(summary,indent=2),encoding="utf8")
    print(json.dumps({k:v for k,v in summary.items() if k not in ("representatives",)},indent=2))
    for row in representatives:
        print(row["title"], "levels",row["true_levels"], "valid",row["valid"],
              "fixed/adaptive BER",row["fixed_ber"],row["adaptive_ber"],"capture",row["captured"])


if __name__ == "__main__":
    main()
