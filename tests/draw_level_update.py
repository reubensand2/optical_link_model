"""Illustrate one decision-directed level update for slide 10.

Run from optical_link_model:
    python tests/draw_level_update.py

The estimates are illustrative, not a captured simulation state. The sample's
class is computed using their midpoint thresholds. The arrow shows direction,
not the much smaller numerical LMS step. Saves PNG and SVG.
"""

from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


BLUE = "#2864a5"
ORANGE = "#cc6600"
GRAY = "#888888"


def main():
    estimates = np.array([-40., -12., 16., 40.])
    sample = -17.
    mu = 1 / 64
    thresholds = (estimates[:-1] + estimates[1:]) / 2
    selected = int(np.searchsorted(thresholds, sample, side="right"))
    new_estimate = estimates[selected] + mu * (sample - estimates[selected])

    plt.rcParams.update({"font.family": "sans-serif",
                         "font.sans-serif": ["Arial", "DejaVu Sans"],
                         "font.size": 16, "svg.fonttype": "none"})
    fig, ax = plt.subplots(figsize=(10, 5.8))
    ax.set(xlim=(0, 10), ylim=(-52, 53))
    ax.axis("off")

    # A common vertical scale places all estimates and the sample in ADC units.
    ax.annotate("", xy=(.85, 49), xytext=(.85, -46),
                arrowprops={"arrowstyle": "->", "lw": 1.3, "color": "0.4"})
    ax.text(.25, 0, "ADC code (LSB)", rotation=90, ha="center", va="center",
            fontsize=16, color="0.35")
    for index, value in enumerate(estimates):
        color = BLUE if index == selected else GRAY
        ax.plot([1.35, 2.55], [value, value], color=color, lw=3)
        if index != selected:
            ax.text(2.9, value, rf"$\hat L_{index} = {value:g}$",
                    color=color, va="center", fontsize=18)
        else:
            ax.text(2.9, value + 5, rf"$\hat L_{index} = {value:g}$",
                    color=color, va="center", fontsize=19)

    ax.scatter([1.95], [sample], color=ORANGE, s=100, zorder=4)
    ax.annotate(rf"Sample $x = {sample:g}$", xy=(1.95, sample),
                xytext=(2.9, -29), color=ORANGE, fontsize=18, va="center",
                arrowprops={"arrowstyle": "-", "color": ORANGE, "lw": 1.2})
    ax.annotate("", xy=(2.65, sample + .5), xytext=(2.65, estimates[selected]),
                arrowprops={"arrowstyle": "-|>", "mutation_scale": 17,
                            "color": BLUE, "lw": 2})

    ax.text(5.7, 30, f"Decided class: {selected}", fontsize=20, color=BLUE)
    ax.text(5.7, 12,
            rf"$\hat L_{selected}^{{\mathrm{{new}}}} = \hat L_{selected}"
            rf" + \mu\,(x-\hat L_{selected})$", fontsize=23, color=BLUE)
    ax.text(5.7, -3, r"$\mu = 1/64$", fontsize=18, color="0.35")
    ax.text(5.7, -16, f"New estimate: {new_estimate:.6f}", fontsize=17, color="0.35")
    ax.text(5.7, -34, "Only the decided class updates", fontsize=17, color="0.2")
    # fig.text(.5, .045, "Illustrative estimates; arrow indicates update direction, not step size.",
    #          ha="center", fontsize=11, color="0.45")

    fig.subplots_adjust(left=.02, right=.98, top=.98, bottom=.1)
    output = Path(__file__).resolve().parents[1] / "results" / "level_update_figures"
    output.mkdir(parents=True, exist_ok=True)
    for extension in ("png", "svg"):
        path = output / f"level_update_example.{extension}"
        fig.savefig(path, dpi=300, facecolor="white")
        print(f"Saved {path}")
    plt.close(fig)
    print(f"Class {selected}: {estimates[selected]:g} -> {new_estimate:g}")


if __name__ == "__main__":
    main()
