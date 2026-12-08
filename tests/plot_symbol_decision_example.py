"""Illustrate static MZM decisions with frozen linear-reference thresholds.

From optical_link_model:
    python tests/plot_symbol_decision_example.py

Uses measured levels and thresholds from the saved frozen-linear experiment.
The eight-symbol sequence is illustrative, not an extracted PRBS trace.
Requires NumPy and Matplotlib. Saves PNG and SVG without changing run results.
"""

import argparse
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


ROOT = Path(__file__).resolve().parents[1]
SYMBOLS = np.array([-3, -1, 1, 3])
GRAY = ("00", "01", "11", "10")
BLUE = "#2864a5"
RED = "#bf382b"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results-dir", type=Path,
                        default=ROOT / "results" / "mzm_frozen_linear_2k")
    parser.add_argument("--output-dir", type=Path,
                        default=ROOT / "results" / "symbol_decision_figures")
    args = parser.parse_args()
    config = json.loads((args.results_dir / "summary.json").read_text())
    if config["experiment"] != "static_mzm_frozen_linear_ber" or config["noise"]:
        raise ValueError("Expected the saved noiseless static MZM BER experiment")
    levels = np.array(config["levels_adc_code"])
    thresholds = np.array(config["measurement_thresholds_adc_code"])
    if not np.all(np.diff(levels) > 0) or not np.all(np.diff(thresholds) > 0):
        raise ValueError("Levels and thresholds must be ordered")

    # Each class occurs twice; inner classes make one Gray-bit error apiece
    # with the original linear thresholds. No temporal/channel effects implied.
    tx_class = np.array([0, 1, 2, 3, 2, 0, 3, 1])
    samples = levels[tx_class]
    # SV slicer uses x < threshold, so equality belongs to the higher class.
    rx_class = np.searchsorted(thresholds, samples, side="right")
    wrong = rx_class != tx_class
    x = np.arange(1, len(samples) + 1)
    bit_errors = sum(a != b for tx, rx in zip(tx_class, rx_class)
                     for a, b in zip(GRAY[tx], GRAY[rx]))

    plt.rcParams.update({
        "font.family": "sans-serif", "font.sans-serif": ["Arial", "DejaVu Sans"],
        "font.size": 15, "axes.labelsize": 16, "svg.fonttype": "none",
    })
    fig, (ax, labels) = plt.subplots(
        2, 1, figsize=(11, 6.8), gridspec_kw={"height_ratios": [3, 1.5]},
    )
    for position in x[wrong]:
        labels.axvspan(position - .28, position + .28, color=RED, alpha=.07, lw=0)
    for index, threshold in enumerate(thresholds):
        ax.axhline(threshold, color="0.45", linestyle="--", linewidth=1.3,
                   label="Frozen linear thresholds" if index == 0 else None)
        ax.text(8.42, threshold, f"{threshold:g}", va="center", fontsize=12,
                color="0.35", bbox={"facecolor": "white", "edgecolor": "none", "pad": 1})
    ax.scatter(x[~wrong], samples[~wrong], color=BLUE, s=85, zorder=4,
               label="Correct decision")
    ax.scatter(x[wrong], samples[wrong], color=RED, marker="X", s=110, zorder=5,
               label="Wrong decision")
    for class_index, offset in ((1, -25), (2, 25)):
        locations = np.flatnonzero(tx_class == class_index)
        if not len(locations):
            continue
        i = locations[0]
        threshold = thresholds[0 if class_index == 1 else 2]
        operator = "<" if class_index == 1 else ">"
        text = (f"{samples[i]:g} {operator} {threshold:g}\n"
                f"{SYMBOLS[class_index]:+d} decided as {SYMBOLS[rx_class[i]]:+d}")
        ax.annotate(text, xy=(x[i], samples[i]), xytext=(x[i] + .65, offset * 1.3),
                    fontsize=12, color=RED, ha="center", va="center",
                    arrowprops={"arrowstyle": "->", "color": RED, "lw": 1.2},
                    bbox={"facecolor": "white", "edgecolor": "none", "pad": 2})
    ax.set(xlim=(.5, 8.9), ylim=(-62, 70), ylabel="Received ADC code (LSB)",
           xticks=x, yticks=[-44, -17, 0, 17, 44])
    ax.tick_params(axis="x", bottom=False, labelbottom=False)
    ax.spines[["top", "right", "bottom"]].set_visible(False)
    ax.legend(loc="upper center", ncol=3, frameon=False, fontsize=12)

    labels.set(xlim=(.5, 8.9), ylim=(-.45, 1.65), xticks=x, xlabel="Symbol index")
    labels.set_yticks([1.1, .1], ["Transmitted", "Decided"])
    labels.tick_params(axis="y", length=0, pad=12)
    labels.spines[["top", "left", "right"]].set_visible(False)
    for i, (tx, rx) in enumerate(zip(tx_class, rx_class)):
        for class_index, y, is_rx in ((tx, 1.1, False), (rx, .1, True)):
            color = RED if is_rx and wrong[i] else "0.2"
            labels.text(x[i], y + .2, f"{SYMBOLS[class_index]:+d}",
                        ha="center", va="center", color=color, fontsize=15)
            for j, bit in enumerate(GRAY[class_index]):
                bit_color = RED if is_rx and bit != GRAY[tx][j] else "0.25"
                labels.text(x[i] + (j - .5) * .15, y - .15, bit,
                            ha="center", va="center", color=bit_color,
                            fontweight="bold" if bit_color == RED else "normal", fontsize=15)
    fig.text(.56, .035, "Illustrative sequence using measured noiseless levels; red bits are incorrect.",
             ha="center", fontsize=11, color="0.4")
    fig.subplots_adjust(left=.15, right=.97, top=.97, bottom=.15, hspace=.12)
    args.output_dir.mkdir(parents=True, exist_ok=True)
    for extension in ("png", "svg"):
        path = args.output_dir / f"symbol_decision_example.{extension}"
        fig.savefig(path, dpi=300, facecolor="white")
        print(f"Saved {path}")
    plt.close(fig)
    print(f"Illustrative sequence: {wrong.sum()} symbol errors; "
          f"{bit_errors} bit errors / {2 * len(samples)} bits.")
    print(f"Full simulation BER (separate measurement): {config['ber']:.8g}")


if __name__ == "__main__":
    main()
