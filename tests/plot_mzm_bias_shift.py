"""Plot MZM curves at the initial and final biases of the drift experiment.

From optical_link_model:
    python tests/plot_mzm_bias_shift.py

Analytical power curves with the same four transmitter drive voltages marked.
Bias endpoints and Vpi come from the saved drift summary. Laser power and drive
levels match plot_optical_transfer.py. No simulation is run or modified.
"""

import argparse
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from plot_optical_transfer import DRIVE_LEVELS_V, LASER_POWER_W


ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results-dir", type=Path,
                        default=ROOT / "results" / "mzm_bias_drift_2k")
    parser.add_argument("--output-dir", type=Path,
                        default=ROOT / "results" / "optical_transfer_figures")
    args = parser.parse_args()
    summary = json.loads((args.results_dir / "summary.json").read_text())
    if summary["experiment"] != "mzm_bias_drift":
        raise ValueError("Expected a saved MZM bias-drift summary")
    initial_bias = summary["base_bias_v"]
    final_bias = initial_bias + summary["drift_delta_v"]
    vpi = summary["vpi_v"]
    if vpi <= 0:
        raise ValueError("Vpi must be positive")

    def power_mw(voltage, bias):
        return 1e3 * .5 * LASER_POWER_W * (
            1 + np.cos(np.pi * (bias + voltage) / vpi)
        )

    plt.rcParams.update({"font.family": "sans-serif",
                         "font.sans-serif": ["Arial", "DejaVu Sans"],
                         "font.size": 16, "axes.labelsize": 17,
                         "svg.fonttype": "none"})
    fig, ax = plt.subplots(figsize=(9, 5.3), layout="constrained")
    voltage = np.linspace(-3, 3, 1201)
    for level in DRIVE_LEVELS_V:
        ax.axvline(level, color="0.85", linewidth=1, linestyle=":", zorder=0)
    for bias, color, marker, label in (
        (initial_bias, "#cc6600", "o", f"Initial bias: {initial_bias:.1f} V"),
        (final_bias, "#7952a3", "D", f"After drift: {final_bias:.1f} V"),
    ):
        ax.plot(voltage, power_mw(voltage, bias), color=color, lw=2.8, label=label)
        ax.scatter(DRIVE_LEVELS_V, power_mw(DRIVE_LEVELS_V, bias), color=color,
                   marker=marker, s=75, edgecolor="white", linewidth=.8, zorder=4)
    ax.set(xlim=(-3.05, 3.05), ylim=(-.03, 2.15),
           xlabel="Differential drive voltage (V)",
           ylabel="Optical output power (mW)",
           xticks=np.arange(-3, 4), yticks=np.arange(0, 2.01, .5))
    ax.spines[["top", "right"]].set_visible(False)
    ax.tick_params(length=5, pad=7)
    ax.grid(axis="y", color="0.92", linewidth=.8)
    ax.set_axisbelow(True)
    ax.legend(loc="upper left", frameon=False, fontsize=14)

    args.output_dir.mkdir(parents=True, exist_ok=True)
    for extension in ("png", "svg"):
        destination = args.output_dir / f"mzm_bias_shift.{extension}"
        fig.savefig(destination, dpi=300, facecolor="white")
        print(f"Saved {destination}")
    plt.close(fig)
    print(f"Bias {initial_bias:g} -> {final_bias:g} V; Vpi = {vpi:g} V.")


if __name__ == "__main__":
    main()
