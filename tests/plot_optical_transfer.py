"""Generate analytical optical-transfer figures for presentation slides 3/4.

From optical_link_model:
    python tests/plot_optical_transfer.py
    python tests/plot_optical_transfer.py --output-dir results/my_figures

Requires NumPy and Matplotlib. No simulation or saved results are modified.
Outputs PNG (300 dpi) and SVG versions of the linear and overlaid curves.
"""

import argparse
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


# Match optical_link.sv, transmit/optical_device.sv, and the saved linear run.
LASER_POWER_W = 2.0e-3
LINEAR_BIAS_W = 1.0e-3
LINEAR_SLOPE_W_PER_V = 0.25e-3
V_PI_V = 6.0
V_BIAS_V = -3.0
DAC_FULL_SCALE_V = 4.0
DAC_BITS = 7
DAC_CODES = np.array([-63, -21, 21, 63])
DRIVE_LEVELS_V = DAC_CODES * DAC_FULL_SCALE_V / (2**DAC_BITS)

LINEAR_COLOR = "#2864a5"
MZM_COLOR = "#cc6600"


def linear_power(voltage):
    """Original ideal linear power transfer, within the plotted drive range."""
    return LINEAR_BIAS_W + LINEAR_SLOPE_W_PER_V * voltage


def mzm_power(voltage):
    """Lossless push-pull response; voltage is already differential."""
    return 0.5 * LASER_POWER_W * (
        1.0 + np.cos(np.pi * (V_BIAS_V + voltage) / V_PI_V)
    )


def plot_transfer(output_dir, include_mzm):
    # +/-3 V shows the monotonic MZM branch around the selected bias.
    # Only the four marked voltages are used by the simulated PAM4 transmitter.
    voltage = np.linspace(-3.0, 3.0, 1201)
    fig, ax = plt.subplots(figsize=(9.0, 5.3), layout="constrained")
    for level in DRIVE_LEVELS_V:
        ax.axvline(level, color="0.85", linewidth=1.0, linestyle=":", zorder=0)

    ax.plot(voltage, 1e3 * linear_power(voltage), color=LINEAR_COLOR,
            linewidth=2.8, label="Ideal linear transfer")
    ax.scatter(DRIVE_LEVELS_V, 1e3 * linear_power(DRIVE_LEVELS_V),
               color=LINEAR_COLOR, marker="s", s=65, edgecolor="white",
               linewidth=0.8, zorder=4)
    if include_mzm:
        ax.plot(voltage, 1e3 * mzm_power(voltage), color=MZM_COLOR,
                linewidth=2.8, label="MZM transfer")
        ax.scatter(DRIVE_LEVELS_V, 1e3 * mzm_power(DRIVE_LEVELS_V),
                   color=MZM_COLOR, marker="o", s=75, edgecolor="white",
                   linewidth=0.8, zorder=5)

    ax.set(xlim=(-3.05, 3.05), ylim=(-0.03, 2.15),
           xlabel="Differential drive voltage (V)",
           ylabel="Optical output power (mW)",
           xticks=np.arange(-3, 4, 1), yticks=np.arange(0, 2.01, 0.5))
    ax.spines[["top", "right"]].set_visible(False)
    ax.tick_params(length=5, pad=7)
    ax.grid(axis="y", color="0.92", linewidth=0.8)
    ax.set_axisbelow(True)
    ax.legend(loc="upper left", frameon=False, fontsize=14)

    stem = "optical_transfer_comparison" if include_mzm else "optical_transfer_linear"
    for extension in ("png", "svg"):
        path = output_dir / f"{stem}.{extension}"
        fig.savefig(path, dpi=300, facecolor="white")
        print(f"Saved {path}")
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output-dir", type=Path,
        default=Path(__file__).resolve().parents[1] / "results" / "optical_transfer_figures",
        help="Destination for the two figures (each saved as PNG and SVG).",
    )
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    plt.rcParams.update({
        "font.family": "sans-serif", "font.sans-serif": ["Arial", "DejaVu Sans"],
        "font.size": 16, "axes.labelsize": 17, "svg.fonttype": "none",
    })
    plot_transfer(args.output_dir, include_mzm=False)
    plot_transfer(args.output_dir, include_mzm=True)
    print("\nMarked operating points (analytical, before photodetection/ADC):")
    for voltage, linear, mzm in zip(
        DRIVE_LEVELS_V, 1e3 * linear_power(DRIVE_LEVELS_V),
        1e3 * mzm_power(DRIVE_LEVELS_V),
    ):
        print(f"  {voltage:+.5f} V: linear {linear:.5f} mW, MZM {mzm:.5f} mW")


if __name__ == "__main__":
    main()
