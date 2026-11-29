"""Tests for Phase 14 multi-seed sensitivity and cold-start evaluation study."""

from simulator.analytics.study import render_markdown_report, run_phase14_study


def test_phase14_study_is_reproducible_and_monotonic_with_acceptance_and_density() -> None:
    r1 = run_phase14_study(seeds=[11, 42], days=30, skus_per_shop=10)
    r2 = run_phase14_study(seeds=[11, 42], days=30, skus_per_shop=10)

    assert r1["resultsSha256"] == r2["resultsSha256"]
    assert r1 == r2

    acc = r1["sweeps"]["acceptanceRate"]
    assert len(acc) == 3
    # Higher swap acceptance should yield >= cash released and >= swaps completed
    assert acc[-1]["impact"]["swapsCompletedMean"] >= acc[0]["impact"]["swapsCompletedMean"]
    assert acc[-1]["impact"]["cashReleasedInrMean"] >= acc[0]["impact"]["cashReleasedInrMean"]

    density = r1["sweeps"]["networkDensity"]
    assert len(density) == 4
    # Larger network (30 shops) should generate strictly more pooled group-buy savings than 4 shops
    assert (
        density[-1]["impact"]["groupbuySavingsInrMean"]
        > density[0]["impact"]["groupbuySavingsInrMean"]
    )

    md = render_markdown_report(r1)
    assert "Phase 14 Paired With/Without-Exchange Evaluation Report" in md
    assert r1["resultsSha256"] in md
