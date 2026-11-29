"""Multi-seed paired With/Without-Exchange sensitivity and cold-start evaluation runner."""

import json
import statistics
from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path
from typing import Any

from .experiment import PairedExperimentRequest, execute_paired_experiment


@dataclass(frozen=True)
class SweepPoint:
    label: str
    shop_count: int
    skus_per_shop: int
    days: int
    acceptance_rate: float
    radius_km: float


def _aggregate_point(point: SweepPoint, seeds: list[int]) -> dict[str, Any]:
    runs = [
        execute_paired_experiment(
            PairedExperimentRequest(
                seed=seed,
                shop_count=point.shop_count,
                skus_per_shop=point.skus_per_shop,
                days=point.days,
                acceptance_rate=point.acceptance_rate,
                radius_km=point.radius_km,
            )
        )
        for seed in seeds
    ]

    dead_stock_red = [r.deltas["deadStockReductionPct"] for r in runs]
    stockout_red = [r.deltas["stockoutReductionPct"] for r in runs]
    cash_rel = [r.deltas["cashReleasedInr"] for r in runs]
    gb_savings = [r.deltas["groupbuySavingsInr"] for r in runs]
    swaps = [r.with_exchange.swaps_completed for r in runs]
    without_dead = [r.without_exchange.dead_stock_value_inr for r in runs]
    with_dead = [r.with_exchange.dead_stock_value_inr for r in runs]
    without_stockout_pct = [r.without_exchange.stockout_rate_pct for r in runs]
    with_stockout_pct = [r.with_exchange.stockout_rate_pct for r in runs]

    def _mean_std(values: list[float | int]) -> tuple[float, float]:
        fvals = [float(v) for v in values]
        mean_v = statistics.mean(fvals)
        std_v = statistics.stdev(fvals) if len(fvals) > 1 else 0.0
        return round(mean_v, 2), round(std_v, 2)

    ds_mean, ds_std = _mean_std(dead_stock_red)
    so_mean, so_std = _mean_std(stockout_red)
    cash_mean, cash_std = _mean_std(cash_rel)
    gb_mean, gb_std = _mean_std(gb_savings)
    swaps_mean, swaps_std = _mean_std(swaps)

    return {
        "label": point.label,
        "params": {
            "shopCount": point.shop_count,
            "skusPerShop": point.skus_per_shop,
            "days": point.days,
            "acceptanceRate": point.acceptance_rate,
            "radiusKm": point.radius_km,
            "seeds": seeds,
        },
        "withoutExchange": {
            "deadStockValueInrMean": round(statistics.mean(without_dead), 2),
            "stockoutRatePctMean": round(statistics.mean(without_stockout_pct), 3),
        },
        "withExchange": {
            "deadStockValueInrMean": round(statistics.mean(with_dead), 2),
            "stockoutRatePctMean": round(statistics.mean(with_stockout_pct), 3),
        },
        "impact": {
            "deadStockReductionPctMean": ds_mean,
            "deadStockReductionPctStd": ds_std,
            "stockoutReductionPctMean": so_mean,
            "stockoutReductionPctStd": so_std,
            "cashReleasedInrMean": cash_mean,
            "cashReleasedInrStd": cash_std,
            "groupbuySavingsInrMean": gb_mean,
            "groupbuySavingsInrStd": gb_std,
            "swapsCompletedMean": swaps_mean,
            "swapsCompletedStd": swaps_std,
        },
    }


def run_phase14_study(
    seeds: list[int] | None = None,
    *,
    days: int = 60,
    skus_per_shop: int = 15,
) -> dict[str, Any]:
    """Run deterministic multi-seed baseline, sensitivity, and cold-start density sweeps."""
    active_seeds = seeds if seeds is not None else [11, 22, 33, 42, 77]

    acceptance_sweep = [
        _aggregate_point(
            SweepPoint(
                label=f"accept_{int(rate * 100)}pct",
                shop_count=15,
                skus_per_shop=skus_per_shop,
                days=days,
                acceptance_rate=rate,
                radius_km=5.0,
            ),
            active_seeds,
        )
        for rate in (0.25, 0.45, 0.65)
    ]

    radius_sweep = [
        _aggregate_point(
            SweepPoint(
                label=f"radius_{int(radius)}km",
                shop_count=15,
                skus_per_shop=skus_per_shop,
                days=days,
                acceptance_rate=0.45,
                radius_km=radius,
            ),
            active_seeds,
        )
        for radius in (2.0, 4.0, 6.0)
    ]

    density_sweep = [
        _aggregate_point(
            SweepPoint(
                label=f"shops_{count}",
                shop_count=count,
                skus_per_shop=skus_per_shop,
                days=days,
                acceptance_rate=0.45,
                radius_km=5.0,
            ),
            active_seeds,
        )
        for count in (4, 10, 20, 30)
    ]

    report: dict[str, Any] = {
        "schemaVersion": "1.0.0",
        "seeds": active_seeds,
        "horizonDays": days,
        "skusPerShop": skus_per_shop,
        "sweeps": {
            "acceptanceRate": acceptance_sweep,
            "radiusKm": radius_sweep,
            "networkDensity": density_sweep,
        },
    }

    canonical = json.dumps(report, sort_keys=True, separators=(",", ":")).encode("utf-8")
    report["resultsSha256"] = sha256(canonical).hexdigest()
    return report


def render_markdown_report(report: dict[str, Any]) -> str:
    """Render a clean Markdown evaluation report from the study JSON output."""
    seeds_str = ", ".join(str(s) for s in report["seeds"])
    lines: list[str] = [
        "# Phase 14 Paired With/Without-Exchange Evaluation Report",
        "",
        (
            "All results below are deterministically generated by `simulator.analytics.study` across "
            f"paired seeds `[{seeds_str}]` over a `{report['horizonDays']}`-day horizon "
            f"(`{report['skusPerShop']}` SKUs/shop)."
        ),
        "",
        f"- **Results SHA-256:** `{report['resultsSha256']}`",
        (
            "- **Reproduce:** `python -m simulator.analytics.study "
            "--json-out docs/evaluation-results.json --md-out docs/evaluation-report.md`"
        ),
        "",
    ]

    def _append_table(title: str, param_col: str, rows: list[dict[str, Any]], key: str) -> None:
        lines.extend(
            [
                f"## {title}",
                "",
                (
                    f"| {param_col} | Swaps (mean ± sd) | Dead Stock Reduction % | "
                    "Stockout Reduction % | Cash Released (INR) | Group-Buy Savings (INR) |"
                ),
                "| :--- | :---: | :---: | :---: | :---: | :---: |",
            ]
        )
        for row in rows:
            p = row["params"]
            imp = row["impact"]
            val = p[key]
            lines.append(
                f"| `{val}` | {imp['swapsCompletedMean']:.1f} ± {imp['swapsCompletedStd']:.1f} "
                f"| {imp['deadStockReductionPctMean']:.2f}% ± {imp['deadStockReductionPctStd']:.2f}% "
                f"| {imp['stockoutReductionPctMean']:.2f}% ± {imp['stockoutReductionPctStd']:.2f}% "
                f"| ₹{imp['cashReleasedInrMean']:,.2f} ± ₹{imp['cashReleasedInrStd']:,.2f} "
                f"| ₹{imp['groupbuySavingsInrMean']:,.2f} ± ₹{imp['groupbuySavingsInrStd']:,.2f} |"
            )
        lines.append("")

    _append_table(
        "1. Acceptance-Rate Sensitivity Sweep (15 Shops, 5 km Radius)",
        "Acceptance Rate",
        report["sweeps"]["acceptanceRate"],
        "acceptanceRate",
    )
    _append_table(
        "2. Swap Radius Sensitivity Sweep (15 Shops, 0.45 Acceptance)",
        "Radius (km)",
        report["sweeps"]["radiusKm"],
        "radiusKm",
    )
    _append_table(
        "3. Cold-Start & Network Density Sweep (0.45 Acceptance, 5 km Radius)",
        "Shop Count",
        report["sweeps"]["networkDensity"],
        "shopCount",
    )

    return "\n".join(lines) + "\n"


def main() -> None:
    import argparse

    parser = argparse.ArgumentParser(description="Run Phase 14 paired evaluation study")
    parser.add_argument("--json-out", type=Path, required=True)
    parser.add_argument("--md-out", type=Path, required=True)
    parser.add_argument("--days", type=int, default=60)
    parser.add_argument("--skus", type=int, default=15)
    args = parser.parse_args()

    report = run_phase14_study(days=args.days, skus_per_shop=args.skus)

    args.json_out.parent.mkdir(parents=True, exist_ok=True)
    args.json_out.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    args.md_out.parent.mkdir(parents=True, exist_ok=True)
    args.md_out.write_text(render_markdown_report(report), encoding="utf-8")

    print(
        f"EVALUATION STUDY COMPLETE: sha256={report['resultsSha256']} "
        f"json={args.json_out} md={args.md_out}"
    )


if __name__ == "__main__":
    main()
