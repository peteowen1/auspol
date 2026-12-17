"""Unit tests for scripts/score_vic2026_final_benchmark.py."""
from __future__ import annotations

import csv
import importlib.util
import pathlib

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "scripts" / "score_vic2026_final_benchmark.py"
spec = importlib.util.spec_from_file_location("score_vic2026_final_benchmark", SCRIPT)
assert spec and spec.loader
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def test_declared_results_csv_has_88_seats_and_matches_freeze_scoring():
    res_csv = pathlib.Path(__file__).resolve().parents[1] / "docs" / "benchmarks" / "vic2026" / "vic2026-declared-results.csv"
    assert res_csv.is_file()
    rows = list(csv.DictReader(open(res_csv, encoding="utf-8")))
    assert len(rows) == 88
    assert all(r["status"] == "declared" for r in rows)

    party_map = {
        "Liberal": "LNP",
        "The Nationals": "LNP",
        "The Greens": "GRN",
        "Australian Labor Party": "ALP",
        "One Nation Victoria": "ONP",
    }
    actual = {r["district"]: party_map[r["winner"]] for r in rows}
    assert sum(1 for v in actual.values() if v == "LNP") == 74
    assert sum(1 for v in actual.values() if v == "GRN") == 9
    assert sum(1 for v in actual.values() if v == "ALP") == 3
    assert sum(1 for v in actual.values() if v == "ONP") == 2

    # Score frozen 2026-11-27 captures offline (zero network) and verify exact parity with score_benchmarks_vic2026.R
    f27 = {r["key"]: r for r in mod.score_freeze("2026-11-27", actual)}
    assert f27["ours"]["calls_right"] == 52 and f27["ours"]["calls_n"] == 88
    assert f27["ours"]["logloss"] == 0.7547
    assert f27["poliwave"]["calls_right"] == 71 and f27["poliwave"]["logloss"] == 0.4964
    assert f27["aeforecasts"]["calls_right"] == 68 and f27["aeforecasts"]["logloss"] == 0.5873

    # Score 2026-11-28 + rerun offline and verify Senate-flow rerun improves log-loss & hits ONP=2
    f28 = {r["key"]: r for r in mod.score_freeze("2026-11-28", actual, include_rerun=True)}
    assert f28["ours-rerun"]["logloss"] < f28["ours"]["logloss"] - 0.10
    assert f28["ours-rerun"]["called_counts"]["ONP"] == 2
