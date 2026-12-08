"""Plot saved linear or MZM characterization results; no link resimulation.

python tests/plot_ideal_results.py results/ideal_smoke_2k
python tests/plot_ideal_results.py results/mzm_static_2k --reference results/ideal_smoke_2k
python tests/plot_ideal_results.py results/mzm_static_2k --calibrated-only
Requires Matplotlib. Reads the saved effective configuration and measured codes.
"""
import argparse
import csv
import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


def load_results(folder):
    summary = json.loads((folder / "summary.json").read_text())
    assert summary["status"] == "passed"
    with (folder / "levels.csv").open(newline="") as stream:
        rows = list(csv.DictReader(stream))
    assert len(rows) == 4
    assert sum(int(row["sample_count"]) for row in rows) == summary["samples"]
    if summary["experiment"] == "ideal_linear":
        assert summary["samples"] * 2 == summary["compared_bits"]
    elif summary["experiment"] == "static_mzm_characterization":
        assert summary["ber_measured"] is False and summary["ber"] is None
    else:
        raise ValueError("Expected linear or static MZM characterization results")
    levels = summary["levels_adc_code"]
    assert levels == [int(row["observed_adc_code"]) for row in rows]
    return summary, rows


def plot_calibrated_levels(folder, summary):
    """Slide figure: unchanged MZM levels with only corrected boundaries."""
    with plt.rc_context({"font.size": 16, "svg.fonttype": "none"}):
        fig, ax = plt.subplots(figsize=(8, 5), layout="constrained")
        levels = summary["levels_adc_code"]
        ax.scatter(range(4), levels, color="tab:blue", s=90,
                   label="MZM levels", zorder=3)
        for index, threshold in enumerate(summary["oracle_midpoints_adc_code"]):
            ax.axhline(threshold, color="tab:orange", linestyle="--", linewidth=1.8,
                       label="Calibrated thresholds" if index == 0 else None)
            ax.text(3.25, threshold, f"{threshold:g}", va="center", ha="left",
                    fontsize=12, color="tab:orange",
                    bbox={"facecolor": "white", "edgecolor": "none", "pad": 1})
        ax.set(xlim=(-.4, 3.65), ylim=(-60, 68), xticks=range(4),
               xticklabels=["-3", "-1", "+1", "+3"],
               yticks=[-44, -17, 0, 17, 44],
               xlabel="Transmitted PAM4 symbol", ylabel="Received ADC code (LSB)")
        ax.spines[["top", "right"]].set_visible(False)
        ax.legend(loc="upper left", frameon=False, fontsize=12)
        for extension in ("png", "svg"):
            path = folder / f"mzm_calibrated_levels.{extension}"
            fig.savefig(path, dpi=300, facecolor="white")
            print(f"Saved {path}")
        plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--reference", type=Path, help="Saved ideal linear run to overlay on MZM results")
    parser.add_argument("--calibrated-only", action="store_true",
                        help="Minimal MZM level plot with corrected thresholds only")
    args = parser.parse_args()
    folder = args.folder
    summary, rows = load_results(folder)
    levels = summary["levels_adc_code"]
    is_mzm = summary["experiment"] == "static_mzm_characterization"
    if args.calibrated_only:
        if not is_mzm or args.reference:
            parser.error("--calibrated-only requires MZM results without --reference")
        plot_calibrated_levels(folder, summary)
        return
    fig, axes = plt.subplots(1, 2, figsize=(11, 5))
    if args.reference:
        if not is_mzm:
            raise ValueError("--reference is intended for an MZM comparison")
        reference, _ = load_results(args.reference)
        if reference["experiment"] != "ideal_linear":
            raise ValueError("The reference must be an ideal linear run")
        for key in ("tia_ohms", "adc_bits", "adc_fs_diff_v", "dac_fs_diff_v",
                    "pd_responsivity_a_per_w", "tia_i_bias_a", "fiber_loss_db", "laser_power_w"):
            if summary[key] != reference[key]:
                raise ValueError(f"Reference has different {key}; comparison would mix configurations")
        if reference["thresholds_adc_code"] != summary["linear_thresholds_adc_code"]:
            raise ValueError("Reference thresholds do not match the frozen linear thresholds")
        axes[0].scatter(range(4), reference["levels_adc_code"], marker="x", s=65,
                        color="0.25", label="Measured linear-reference levels", zorder=3)
    axes[0].scatter(range(4), levels, color="tab:blue",
                    label="Measured MZM levels" if is_mzm else "Measured ADC levels", zorder=3)
    thresholds = summary["linear_thresholds_adc_code"] if is_mzm else summary["thresholds_adc_code"]
    for index, threshold in enumerate(thresholds):
        axes[0].axhline(threshold, color="0.4", linestyle="--",
                       label=("Frozen linear thresholds" if is_mzm else "Configured midpoint thresholds")
                       if index == 0 else None)
    if is_mzm:
        for index, threshold in enumerate(summary["oracle_midpoints_adc_code"]):
            axes[0].axhline(threshold, color="tab:orange", linestyle=":",
                           label="Oracle MZM midpoints" if index == 0 else None)
    for index, level in enumerate(levels):
        axes[0].annotate(str(level), (index, level), xytext=(6, 5), textcoords="offset points")
    axes[0].set(xticks=range(4), xticklabels=["-3 / 00", "-1 / 01", "+1 / 11", "+3 / 10"],
                xlabel="PAM4 symbol / Gray label", ylabel="ADC code (LSB)",
                title="Measured levels and slicer thresholds")
    axes[0].margins(x=.12, y=.15)
    axes[0].legend(fontsize=9, loc="upper left")
    probabilities = [int(row["sample_count"]) / summary["samples"] for row in rows]
    axes[1].bar(levels, probabilities, width=1.0, color="tab:blue")
    axes[1].set(xlim=(-64, 64), xlabel="ADC code (LSB)", ylabel="Fraction of measured samples",
                title="ADC-code occupancy")
    if is_mzm:
        title = (f"Static MZM: Vpi {summary['vpi_v']:g} V, bias {summary['bias_v']:g} V ")
                #  f"TIA {summary['tia_ohms']:g} ohm; {summary['samples']:,} samples"
        caption = "Source: saved SystemVerilog characterization after startup settling. BER was not measured."
        filename = "mzm_levels.png"
    else:
        title = (f"Ideal linear link: "
                 f"{summary['bit_errors']:,} errors / {summary['compared_bits']:,} bits")
        caption = "Source: saved SystemVerilog characterization; post-acquisition measurement window."
        filename = "ideal_levels.png"
    # fig.suptitle(title)
    # fig.text(.5, .015, caption, ha="center", fontsize=8)
    fig.tight_layout(rect=(0, .06, 1, .93))
    fig.savefig(folder / filename, dpi=160)
    plt.close(fig)
    print(f"Saved {folder / filename}")


if __name__ == "__main__":
    main()
