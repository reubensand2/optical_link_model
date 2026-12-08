"""Draw the slide-9 decision-directed threshold loop as PNG and editable SVG.

From optical_link_model:
    python tests/draw_adaptive_threshold_loop.py
"""

from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyArrowPatch, Rectangle
from matplotlib.path import Path as DrawingPath


BLUE = "#2864a5"
ORANGE = "#cc6600"
GRAY = "#666666"


def arrow(ax, points, color):
    path = DrawingPath(points, [DrawingPath.MOVETO] +
                       [DrawingPath.LINETO] * (len(points) - 1))
    ax.add_patch(FancyArrowPatch(path=path, arrowstyle="-|>",
                                mutation_scale=18, linewidth=2, color=color))


def block(ax, center, width, label, color):
    x, y = center
    ax.add_patch(Rectangle((x - width / 2, y - .5), width, 1,
                           facecolor="white", edgecolor=color, linewidth=2))
    ax.text(x, y, label, ha="center", va="center", fontsize=19, color=color)


def main():
    plt.rcParams.update({"font.family": "sans-serif",
                         "font.sans-serif": ["Arial", "DejaVu Sans"],
                         "svg.fonttype": "none"})
    fig, ax = plt.subplots(figsize=(11, 4.8))
    ax.set(xlim=(-.15, 11), ylim=(-.8, 4.15), aspect="equal")
    ax.axis("off")

    block(ax, (3.7, 3.2), 2.5, "Slicer", BLUE)
    block(ax, (7.5, 1), 3, "Estimate\nfour levels", ORANGE)
    block(ax, (3.7, 1), 3, "Calculate\nmidpoints", ORANGE)

    arrow(ax, [(0, 3.2), (2.45, 3.2)], BLUE)
    ax.text(.95, 3.65, "Received samples", ha="center", fontsize=17, color=BLUE)
    arrow(ax, [(4.95, 3.2), (10.65, 3.2)], BLUE)
    ax.text(8.1, 3.65, "Decisions", ha="center", fontsize=17, color=BLUE)

    # Both the sample and its decided class are needed for centroid updates.
    arrow(ax, [(9.7, 3.2), (9.7, 1), (9, 1)], BLUE)
    ax.plot(9.7, 3.2, "o", color=BLUE, markersize=5)
    arrow(ax, [(1, 3.2), (1, -.35), (7.5, -.35), (7.5, .5)], GRAY)
    ax.plot(1, 3.2, "o", color=BLUE, markersize=5)
    ax.text(4.7, -.62, "Received samples", ha="center", fontsize=15, color=GRAY)

    arrow(ax, [(6, 1), (5.2, 1)], ORANGE)
    arrow(ax, [(3.7, 1.5), (3.7, 2.7)], ORANGE)
    ax.text(3.95, 2.1, "Updated\nthresholds", ha="left", va="center",
            fontsize=16, color=ORANGE)

    fig.subplots_adjust(left=.025, right=.975, top=.98, bottom=.04)
    folder = Path(__file__).resolve().parents[1] / "results" / "adaptive_loop_figures"
    folder.mkdir(parents=True, exist_ok=True)
    for extension in ("svg", "png"):
        destination = folder / f"adaptive_threshold_loop.{extension}"
        fig.savefig(destination, dpi=300, facecolor="white", bbox_inches="tight", pad_inches=.15)
        print(f"Saved {destination}")
    plt.close(fig)


if __name__ == "__main__":
    main()
