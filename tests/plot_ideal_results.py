"""Plot an SV ideal-characterization run (no link resimulation).

python tests/plot_ideal_results.py results/ideal_smoke_2k
Requires Matplotlib. Reads the saved effective configuration and measured codes.
"""
import csv
import json
import sys
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


def main():
    folder = Path(sys.argv[1])
    summary = json.loads((folder / "summary.json").read_text())
    assert summary["status"] == "passed"
    rows = list(csv.DictReader((folder / "levels.csv").open(newline="")))
    assert len(rows) == 4
    assert sum(int(row["sample_count"]) for row in rows) == summary["samples"]
    assert summary["samples"] * 2 == summary["compared_bits"]
    levels = summary["levels_adc_code"]
    assert levels == [int(row["observed_adc_code"]) for row in rows]
    fig, axes = plt.subplots(1, 2, figsize=(10, 4.4))
    axes[0].scatter(range(4), levels, color="tab:blue", label="Measured ADC level")
    for index, threshold in enumerate(summary["thresholds_adc_code"]):
        axes[0].axhline(threshold, color="0.4", linestyle="--",
                       label="Configured midpoint thresholds" if index == 0 else None)
    for index, level in enumerate(levels):
        axes[0].annotate(str(level), (index, level), xytext=(6, 5), textcoords="offset points")
    axes[0].set(xticks=range(4), xticklabels=["-3 / 00", "-1 / 01", "+1 / 11", "+3 / 10"],
                xlabel="PAM4 symbol / Gray label", ylabel="ADC code (LSB)",
                title="Measured levels and slicer thresholds")
    axes[0].margins(x=.12, y=.15)
    axes[0].legend(fontsize=8, loc="upper left")
    probabilities = [int(row["sample_count"]) / summary["samples"] for row in rows]
    axes[1].bar(levels, probabilities, width=1.0, color="tab:blue")
    axes[1].set(xlim=(-64, 64), xlabel="ADC code (LSB)", ylabel="Fraction of measured samples",
                title="ADC-code occupancy (no added noise)")
    fig.suptitle(f"Ideal linear link: TIA {summary['tia_ohms']:g} ohm; "
                 f"{summary['bit_errors']:,} errors / {summary['compared_bits']:,} bits")
    fig.text(.5, .015, "Source: SystemVerilog characterization; post-acquisition measurement window. "
             "Parameter calculations are saved separately in levels.csv.", ha="center", fontsize=8)
    fig.tight_layout(rect=(0, .06, 1, .93))
    fig.savefig(folder / "ideal_levels.png", dpi=160)
    plt.close(fig)
    print(f"Saved {folder / 'ideal_levels.png'}")


if __name__ == "__main__":
    main()
