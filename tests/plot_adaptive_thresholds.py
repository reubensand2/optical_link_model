"""Plot startup convergence of the saved static-MZM threshold trace.

From optical_link_model:
    python tests/plot_adaptive_thresholds.py results/mzm_adaptive_2k
    python tests/plot_adaptive_thresholds.py results/mzm_adaptive_2k --end-ns 30
    python tests/plot_adaptive_thresholds.py results/mzm_adaptive_2k --full-range

Reads convergence.csv and summary.json; does not simulate or modify run data.
The SV bench records end-of-group states after each 64-symbol group. Use
TRACE_WORDS=0 at simulation runtime to record every group (now the default).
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
    parser.add_argument("folder", type=Path, help="Saved static adaptive results directory")
    parser.add_argument("--end-ns", type=float, default=50,
                        help="End of startup view in ns (default: 50)")
    parser.add_argument("--full-range", action="store_true",
                        help="Show the full recorded duration instead of startup")
    args = parser.parse_args()
    summary = json.loads((args.folder / "summary.json").read_text())
    if summary["experiment"] != "static_mzm_adaptive_ber":
        raise ValueError("Expected static MZM adaptive results")
    with (args.folder / "convergence.csv").open(newline="") as stream:
        rows = list(csv.DictReader(stream))
    if len(rows) < 2 or rows[0]["phase"] != "initial":
        raise ValueError("Trace must include an initial state and updated states")

    symbols = np.array([int(row["adaptive_symbols"]) for row in rows])
    times_ns = np.array([(float(row["time_ps"]) - summary["adaptive_start_ps"]) / 1000
                         for row in rows])
    if np.any(np.diff(symbols) <= 0) or np.any(np.diff(times_ns) <= 0):
        raise ValueError("Trace must be ordered in increasing symbols and time")
    if args.end_ns <= 0:
        parser.error("--end-ns must be positive")
    end_ns = times_ns[-1] if args.full_range else min(args.end_ns, times_ns[-1])
    # Include the first point beyond the view so curves reach its right edge.
    count = min(int(np.searchsorted(times_ns, end_ns, side="right")) + 1, len(rows))
    plot_rows = rows[:count]
    sparse = np.any(np.diff(symbols[:count]) != 64)
    if sparse:
        print("Note: this saved trace has unrecorded groups. Lines connect recorded states.")
        print("Rerun the SV bench with +TRACE_WORDS=0 for a complete group-by-group trace.")

    plt.rcParams.update({"font.family": "sans-serif",
                         "font.sans-serif": ["Arial", "DejaVu Sans"],
                         "font.size": 16, "svg.fonttype": "none"})
    fig, ax = plt.subplots(figsize=(10, 5.2), layout="constrained")
    colors = ["#2864a5", "#cc6600", "#27805c"]
    names = ["Lower threshold", "Middle threshold", "Upper threshold"]
    handles = []
    for key, name, color in zip(
        ("threshold_low", "threshold_mid", "threshold_high"), names, colors,
    ):
        values = [float(row[key]) for row in plot_rows]
        line, = ax.plot(times_ns[:count], values, color=color, linewidth=2.5, label=name)
        handles.append(line)
    for value in summary["oracle_thresholds_adc_code"]:
        ax.axhline(value, color="0.35", linestyle="--", linewidth=1.2, zorder=4)
    handles.append(Line2D([], [], color="0.35", linestyle="--", linewidth=1.2,
                          label="Oracle midpoints"))
    ax.set(xlim=(0, end_ns), ylim=(-38, 47),
           xlabel="Time since adaptation enabled (ns)",
           ylabel="Decision threshold (ADC codes)")
    ax.spines[["top", "right"]].set_visible(False)
    ax.ticklabel_format(axis="x", style="plain", useOffset=False)
    ax.legend(handles=handles, loc="upper center", ncol=2, fontsize=12, frameon=False)
    ax.grid(axis="y", color="0.92", linewidth=.8)
    for extension in ("png", "svg"):
        destination = args.folder / f"threshold_convergence.{extension}"
        fig.savefig(destination, dpi=300, facecolor="white")
        print(f"Saved {destination}")
    plt.close(fig)
    print(f"Displayed 0 to {end_ns:g} ns after adaptation enabled.")


if __name__ == "__main__":
    main()
