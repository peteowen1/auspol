"""Unit tests for scripts/night_side/check_site_integrity.py."""
from __future__ import annotations

import importlib.util
import pathlib

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "scripts" / "night_side" / "check_site_integrity.py"
spec = importlib.util.spec_from_file_location("check_site_integrity", SCRIPT)
assert spec and spec.loader
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def _clean_final_bundle():
    return {
        "night": {
            "built_at": "2026-12-16T11:50:34+1100",
            "night": {"snapshot_stamp": "20261216_110614", "final": True},
            "seats": [
                {"seat": "Broadmeadows", "favourite_prob": 1.0, "parties": [{"party": "GRN", "win_prob": 1.0}]},
            ],
        },
        "raw": {"snapshot_stamp": "20261216_110614"},
        "tcp_totals": {"seats": {"Broadmeadows": [{"party_class": "GRN", "pct": 55.5}, {"party_class": "LNP", "pct": 44.5}]}},
        "final_three": {"snapshot_stamp": "20261216_110614", "final": True, "seats": {}},
        "ws_seats": {"counted_as_at": "20261216_110614", "provisional": False, "rows": [{"district": "Broadmeadows", "model_favourite": "GRN"}]},
        "ws_story": {"counted_as_at": "20261216_110614", "provisional": False},
        "ws_video": {"counted_as_at": "20261216_110614", "provisional": False, "clock": "11:06am 16 Dec"},
        "ws_draw": {"snapshot": "20261216_110614", "provisional": False},
        "ws_vote_flows": {"snapshot": "20261216_110614"},
    }


def test_clean_final_bundle_passes():
    assert mod.check_bundle(_clean_final_bundle()) == []


def test_catches_stale_final_three_and_speculative_seats_on_final():
    b = _clean_final_bundle()
    b["final_three"] = {
        "snapshot_stamp": "20261208_180601",
        "seats": {"Broadmeadows": {"stages": {"3": [{"p": 0.87, "parties": [{"party": "LNP"}, {"party": "ALP"}]}]}}},
    }
    errs = mod.check_bundle(b)
    assert any("STALE sidecar 'final_three'" in e for e in errs)
    assert any("FINAL contradiction risk" in e for e in errs)


def test_catches_story_provisional_flag_on_final():
    b = _clean_final_bundle()
    b["ws_story"]["provisional"] = True
    errs = mod.check_bundle(b)
    assert any("ws_story" in e and "provisional=True" in e for e in errs)


def test_catches_hardcoded_month_drift():
    b = _clean_final_bundle()
    b["ws_video"]["clock"] = "11:06am 16 Nov"
    errs = mod.check_bundle(b)
    assert any("HARDCODED MONTH DRIFT" in e for e in errs)


def test_catches_winner_disagreement():
    b = _clean_final_bundle()
    b["ws_seats"]["rows"][0]["model_favourite"] = "ALP"
    errs = mod.check_bundle(b)
    assert any("WINNER disagreement in Broadmeadows" in e for e in errs)


def test_catches_live_night_final_three_contradiction():
    b = _clean_final_bundle()
    b["night"]["night"]["final"] = False
    b["night"]["seats"][0]["parties"][0]["win_prob"] = 0.995
    b["final_three"] = {
        "snapshot_stamp": "20261216_110614",
        "seats": {"Broadmeadows": {"stages": {"3": [{"p": 0.87, "parties": [{"party": "LNP"}, {"party": "ALP"}, {"party": "ONP"}]}]}}},
    }
    errs = mod.check_bundle(b)
    assert any("CONTRADICTION in Broadmeadows" in e for e in errs)


def test_catches_stale_upper_live_forecast_vs_raw_upper():
    b = _clean_final_bundle()
    b["raw_upper"] = {"snapshot_stamp": "20261216_173430", "final": False}
    b["upper_live"] = {"built_at": "2026-12-08T23:56:24+0000"}
    errs = mod.check_bundle(b)
    assert any("STALE sidecar 'upper_live'" in e for e in errs)

    # Fresh UTC built_at on 16 Dec (08:55Z = 19:55+11) passes cleanly.
    b["upper_live"] = {"built_at": "2026-12-16T08:55:00+0000"}
    assert mod.check_bundle(b) == []

    # Once raw_upper sets final=True, stale upper_live is ignored (UI hides it).
    b["raw_upper"]["final"] = True
    b["upper_live"] = {"built_at": "2026-12-08T23:56:24+0000"}
    assert mod.check_bundle(b) == []
