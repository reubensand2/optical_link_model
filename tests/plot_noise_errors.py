"""Plot noisy drift bit-error counts on a linear scale for slide 15.

From optical_link_model:
    python tests/plot_noise_errors.py results/mzm_bias_drift_noise_2k

The vertical axis fits the largest error count with room for its label.
The title retains the tested bit count. Reads saved results without resimulation.
"""

import argparse
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import FuncFormatter, MaxNLocator


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="Saved noisy MZM drift results")
    args = parser.parse_args()
    summary = json.loads((args.folder / "summary.json").read_text())
    if summary["experiment"] != "mzm_bias_drift" or not summary["noise"]:
        raise ValueError("Expected the noisy MZM bias-drift experiment")
    receivers = {row["name"]: row for row in summary["receivers"]}
    ordered = [receivers[name] for name in ("frozen_mzm", "oracle", "adaptive")]
    totals = {row["compared_bits"] for row in ordered}
    if len(totals) != 1:
        raise ValueError("Receivers must have the same tested bit count")
    total = totals.pop()
    errors = [row["bit_errors"] for row in ordered]
    if total <= 0 or any(value < 0 or value > total for value in errors):
        raise ValueError("Invalid error counts or measurement length")

    plt.rcParams.update({"font.family": "sans-serif",
                         "font.sans-serif": ["Arial", "DejaVu Sans"],
                         "font.size": 16, "svg.fonttype": "none"})
    fig, ax = plt.subplots(figsize=(9, 5.3), layout="constrained")
    bars = ax.bar([0, 1, 2], errors, width=.55,
                  color=["#888888", "#cc6600", "#2864a5"], zorder=3)
    for bar, value in zip(bars, errors):
        ax.annotate(f"{value:,}", (bar.get_x() + bar.get_width() / 2, value),
                    xytext=(0, 7), textcoords="offset points", ha="center",
                    va="bottom", fontsize=18)
    ax.set(xticks=[0, 1, 2],
           xticklabels=["Frozen\ncalibration", "Oracle", "Adaptive"],
           ylabel="Bit errors (count)",
           ylim=(0, max(1, max(errors) * 1.15)), xlim=(-.6, 2.6))
    ax.yaxis.set_major_locator(MaxNLocator(nbins=5, integer=True))
    ax.yaxis.set_major_formatter(FuncFormatter(lambda value, _: f"{value:,.0f}"))
    ax.spines[["top", "right"]].set_visible(False)
    ax.tick_params(axis="x", length=0, pad=10)
    ax.grid(axis="y", color="0.92", lw=.8, zorder=0)
    ax.set_title(f"{total:,} bits tested per receiver ({total // 2:,} PAM4 samples)",
                 fontsize=14, pad=18)
    for extension in ("png", "svg"):
        destination = args.folder / f"noise_error_counts.{extension}"
        fig.savefig(destination, dpi=300, facecolor="white")
        print(f"Saved {destination}")
    plt.close(fig)


if __name__ == "__main__":
    main()
