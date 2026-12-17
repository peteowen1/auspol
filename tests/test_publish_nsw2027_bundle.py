"""Unit tests for scripts/night_side/publish_nsw2027_bundle.py."""
from __future__ import annotations

import importlib.util
import json
import pathlib
import subprocess
import sys

import pytest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "scripts" / "night_side" / "publish_nsw2027_bundle.py"
spec = importlib.util.spec_from_file_location("publish_nsw2027_bundle", SCRIPT)
assert spec and spec.loader
pub = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pub)


def _write_clean_staged_nsw(staging: pathlib.Path, *, stamp: str = "20270412_143000", final: bool = False):
    docs = {
        "nsw2027.json": {
            "built_at": "2027-04-12T14:32:00+1000",
            "night": {
                "snapshot_stamp": stamp,
                "status": "counting_week",
                "final": final,
                "declared_seats": 2 if final else 1,
            },
            "seats": [
                {"seat": "Parramatta", "declared": True, "favourite_prob": 1.0, "parties": [{"party": "ALP", "win_prob": 1.0}]},
                {"seat": "Balmain", "declared": final, "favourite_prob": 1.0 if final else 0.72, "parties": [{"party": "GRN", "win_prob": 1.0 if final else 0.72}]},
            ],
        },
        "raw-nsw2027.json": {"snapshot_stamp": stamp},
        "tcp-totals-nsw2027.json": {
            "seats": {
                "Parramatta": [{"party_class": "ALP", "pct": 56.6}, {"party_class": "LNP", "pct": 43.4}],
                "Balmain": [{"party_class": "GRN", "pct": 51.1}, {"party_class": "ALP", "pct": 48.9}],
            }
        },
        "final-three-nsw2027.json": {
            "snapshot_stamp": stamp,
            "seats": {"Balmain": {"stages": {"3": [{"p": 0.85, "parties": [{"party": "GRN"}, {"party": "ALP"}, {"party": "LNP"}]}]}}},
        },
        "nsw2027-seats.json": {
            "counted_as_at": stamp,
            "provisional": True,
            "rows": [
                {"district": "Parramatta", "model_favourite": "ALP"},
                {"district": "Balmain", "model_favourite": "GRN"},
            ],
        },
        "nsw2027-story.json": {"counted_as_at": stamp, "provisional": True},
        "video.json": {"counted_as_at": stamp, "provisional": True, "clock": "2:30pm 12 Apr"},
        "draw-data.json": {"snapshot": stamp, "provisional": True},
    }
    staging.mkdir(parents=True, exist_ok=True)
    for fname, obj in docs.items():
        with open(staging / fname, "w", encoding="utf-8") as fh:
            json.dump(obj, fh)


def test_dry_run_passes_and_puts_night_last(tmp_path: pathlib.Path):
    _write_clean_staged_nsw(tmp_path, final=False)
    res = pub.publish_bundle(
        election="nsw2027",
        staging_dir=tmp_path,
        stamp="20270412_143000",
        expected_seats=2,
        upload=False,
    )
    assert res["status"] == "counting_week"
    assert res["final"] is False
    assert res["checked_files"] == 8
    assert res["plan"][-1]["slot"] == "night"
    assert res["plan"][-1]["r2_key"] == "auspol/night/nsw2027.json"


def test_final_auto_harmonizes_provisional_and_retires_final_three(tmp_path: pathlib.Path):
    _write_clean_staged_nsw(tmp_path, final=True)
    calls = []

    def fake_runner(cmd, **kwargs):
        calls.append(cmd)
        return subprocess.CompletedProcess(cmd, 0, stdout="Upload complete\n", stderr="")

    res = pub.publish_bundle(
        election="nsw2027",
        staging_dir=tmp_path,
        stamp="20270412_143000",
        expected_seats=2,
        upload=True,
        runner=fake_runner,
    )
    assert res["status"] == "final"
    assert res["final"] is True
    assert len(calls) == 8
    # Confirm night.json was uploaded LAST
    assert "auspol/night/nsw2027.json" in calls[-1][4]
    # Confirm staged files were harmonized on disk
    f3 = json.loads((tmp_path / "final-three-nsw2027.json").read_text(encoding="utf-8"))
    assert f3["final"] is True and f3["seats"] == {}
    story = json.loads((tmp_path / "nsw2027-story.json").read_text(encoding="utf-8"))
    assert story["provisional"] is False
    night = json.loads((tmp_path / "nsw2027.json").read_text(encoding="utf-8"))
    assert night["night"]["status"] == "final" and night["night"]["final"] is True


def test_stale_sidecar_blocks_upload_with_zero_r2_calls(tmp_path: pathlib.Path):
    _write_clean_staged_nsw(tmp_path, final=False)
    # Simulate Vic 2026 failure: final-three stuck 8 days behind night.json
    f3 = json.loads((tmp_path / "final-three-nsw2027.json").read_text(encoding="utf-8"))
    f3["snapshot_stamp"] = "20270404_143000"
    (tmp_path / "final-three-nsw2027.json").write_text(json.dumps(f3), encoding="utf-8")

    calls = []

    def fake_runner(cmd, **kwargs):
        calls.append(cmd)
        return subprocess.CompletedProcess(cmd, 0, stdout="Upload complete\n", stderr="")

    with pytest.raises(pub.IntegrityGateError) as exc:
        pub.publish_bundle(
            election="nsw2027",
            staging_dir=tmp_path,
            stamp="20270412_143000",
            expected_seats=2,
            upload=True,
            runner=fake_runner,
        )
    assert any("STALE sidecar 'final_three'" in e for e in exc.value.errors)
    assert calls == []


def test_hardcoded_wrong_month_blocks_upload(tmp_path: pathlib.Path):
    _write_clean_staged_nsw(tmp_path, final=False)
    vid = json.loads((tmp_path / "video.json").read_text(encoding="utf-8"))
    vid["clock"] = "2:30pm 12 Mar"  # Wrong month on April stamp!
    (tmp_path / "video.json").write_text(json.dumps(vid), encoding="utf-8")

    with pytest.raises(pub.IntegrityGateError) as exc:
        pub.publish_bundle(
            election="nsw2027",
            staging_dir=tmp_path,
            stamp="20270412_143000",
            expected_seats=2,
            upload=False,
        )
    assert any("HARDCODED MONTH DRIFT" in e for e in exc.value.errors)


def test_failed_build_stage_aborts_before_upload(tmp_path: pathlib.Path):
    _write_clean_staged_nsw(tmp_path, final=False)
    stages = [
        {"name": "ok-step", "cmd": [sys.executable, "-c", "print('ok')"]},
        {"name": "broken-step", "cmd": [sys.executable, "-c", "import sys; sys.exit(7)"]},
        {"name": "never-runs", "cmd": [sys.executable, "-c", "print('should not run')"]},
    ]
    with pytest.raises(pub.BuildStageError, match="broken-step"):
        pub.publish_bundle(
            election="nsw2027",
            staging_dir=tmp_path,
            stamp="20270412_143000",
            stages=stages,
            expected_seats=2,
            upload=True,
        )


def test_cli_dry_run_exit_codes(tmp_path: pathlib.Path):
    _write_clean_staged_nsw(tmp_path, final=True)
    rc = pub.main([
        "--election", "nsw2027",
        "--staging-dir", str(tmp_path),
        "--stamp", "20270412_143000",
        "--expected-seats", "2",
        "--dry-run",
    ])
    assert rc == 0

    # Break winner agreement -> exit code 2 (integrity gate fail)
    ws = json.loads((tmp_path / "nsw2027-seats.json").read_text(encoding="utf-8"))
    ws["rows"][0]["model_favourite"] = "LNP"
    (tmp_path / "nsw2027-seats.json").write_text(json.dumps(ws), encoding="utf-8")
    rc2 = pub.main([
        "--election", "nsw2027",
        "--staging-dir", str(tmp_path),
        "--stamp", "20270412_143000",
        "--expected-seats", "2",
        "--dry-run",
    ])
    assert rc2 == 2
