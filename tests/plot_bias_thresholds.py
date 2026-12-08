"""Plot saved bias-drift thresholds in three aligned panels for slide 13.

From optical_link_model:
    python tests/plot_bias_thresholds.py results/mzm_bias_drift_2k
    python tests/plot_bias_thresholds.py results/mzm_bias_drift_noise_2k --end-ns 50

Reads tracking.csv and summary.json; no link simulation is performed.
Also accepts the matching noisy drift results directory.
"""

import argparse
import csv
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
import numpy as np


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="Saved MZM bias-drift results")
    parser.add_argument("--end-ns", type=float,
                        help="Show only the first requested ns; save a separate startup figure")
    args = parser.parse_args()
    summary = json.loads((args.folder / "summary.json").read_text())
    if summary["experiment"] != "mzm_bias_drift":
        raise ValueError("Expected MZM bias-drift results")
    with (args.folder / "tracking.csv").open(newline="") as stream:
        rows = list(csv.DictReader(stream))
    expected_rows = sum(summary[key] for key in ("pre_words", "ramp_words", "post_words"))
    if len(rows) != expected_rows:
        raise ValueError(f"Expected {expected_rows} recorded groups; found {len(rows)}")
    if int(rows[-1]["compared_bits"]) != summary["receivers"][0]["compared_bits"]:
        raise ValueError("Trace and summary measurement lengths differ")
    time_us = np.array([(float(row["time_ps"]) - summary["measurement_start_ps"]) / 1e6
                        for row in rows])
    phases = np.array([int(row["phase"]) for row in rows])
    if np.any(np.diff(time_us) <= 0) or np.any(np.diff(phases) < 0):
        raise ValueError("Expected increasing time and ordered hold/ramp/hold phases")
    if set(phases) != {0, 1, 2}:
        raise ValueError("The figure requires initial hold, bias ramp, and final hold")
    # Boundaries mark the first recorded group in each new phase.
    ramp_start = time_us[np.flatnonzero(phases == 1)[0]]
    ramp_end = time_us[np.flatnonzero(phases == 2)[0]]
    if args.end_ns is not None:
        if args.end_ns <= 0:
            parser.error("--end-ns must be positive")
        time_us = time_us * 1000  # Plot in ns for the startup view.
        ramp_start *= 1000
        ramp_end *= 1000
        end_time = min(args.end_ns, time_us[-1])
        count = min(int(np.searchsorted(time_us, end_time, side="right")) + 1, len(rows))
        plot_rows = rows[:count]
        plot_time = time_us[:count]
        units = "ns"
        stem = "threshold_tracking_startup"
    else:
        end_time = time_us[-1]
        plot_rows = rows
        plot_time = time_us
        units = "µs"
        stem = "threshold_tracking"

    plt.rcParams.update({"font.family": "sans-serif",
                         "font.sans-serif": ["Arial", "DejaVu Sans"],
                         "font.size": 15, "svg.fonttype": "none"})
    fig, axes = plt.subplots(3, 1, figsize=(10, 7.3), sharex=True)
    for ax, suffix, title in zip(axes, ("low", "mid", "high"),
                                 ("Lower threshold", "Middle threshold", "Upper threshold")):
        if ramp_start < end_time:
            ax.axvspan(ramp_start, min(ramp_end, end_time), color="0.92", zorder=0)
        values = {}
        for receiver in ("frozen", "oracle", "adaptive"):
            values[receiver] = np.array([float(row[f"{receiver}_{suffix}"]) for row in plot_rows])
        ax.plot(plot_time, values["frozen"], color="0.4", linestyle=":", lw=2, zorder=4)
        ax.plot(plot_time, values["adaptive"], color="#2864a5", lw=2.6, zorder=3)
        ax.step(plot_time, values["oracle"], where="post", color="#cc6600",
                linestyle="--", lw=1.4, zorder=5)
        minimum = min(np.min(v) for v in values.values())
        maximum = max(np.max(v) for v in values.values())
        pad = max(.15 if args.end_ns is not None else 1.2, (maximum - minimum) * .15)
        ax.set(ylim=(minimum - pad, maximum + 2 * pad), xlim=(0, end_time))
        ax.ticklabel_format(axis="y", style="plain", useOffset=False)
        ax.text(.015, .88, title, transform=ax.transAxes, fontsize=14, va="top")
        ax.spines[["top", "right"]].set_visible(False)
        ax.grid(axis="y", color="0.9", linewidth=.7)

    for start, end, label in ((0, ramp_start, "Hold"),
                              (ramp_start, ramp_end, "Bias ramp"),
                              (ramp_end, time_us[-1], "Hold")):
        end = min(end, end_time)
        if start >= end:
            continue
        axes[0].text((start + end) / 2, 1.07, label,
                     transform=axes[0].get_xaxis_transform(),
                     ha="center", fontsize=12, color="0.4")
    axes[-1].set_xlabel(f"Time since drift measurement started ({units})", fontsize=16)
    fig.supylabel("Decision threshold (ADC codes)", x=.025, fontsize=16)
    fig.legend(handles=[
        Line2D([], [], color="0.4", linestyle=":", lw=2, label="Frozen calibration"),
        Line2D([], [], color="#cc6600", linestyle="--", lw=1.4, label="Oracle midpoint"),
        Line2D([], [], color="#2864a5", lw=2.6, label="Adaptive estimate"),
    ], loc="upper center", bbox_to_anchor=(.53, .99), ncol=3, frameon=False, fontsize=13)
    fig.subplots_adjust(left=.12, right=.98, top=.86, bottom=.11, hspace=.22)
    for extension in ("png", "svg"):
        destination = args.folder / f"{stem}.{extension}"
        fig.savefig(destination, dpi=300, facecolor="white")
        print(f"Saved {destination}")
    plt.close(fig)
    print(f"Used {len(plot_rows)} saved groups; no simulation rerun needed.")


if __name__ == "__main__":
    main()
