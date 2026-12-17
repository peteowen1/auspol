"""Single fail-fast election bundle publisher for NSW 2027 (and future auspol elections).

Replaces the fragmented Vic 2026 multi-loop setup where independent scripts stopped
on different dates and left stale sidecars (`final-three`, `what-swung`, `video`,
`draw`) behind `night.json`.

Guarantees:
  1. Single snapshot stamp across every stage (`--snapshot-dir` / `--stamp`).
  2. Fail-fast stage execution: any non-zero builder exit aborts immediately before R2 upload.
  3. Lifecycle harmonization (`live` -> `counting_week` -> `final`): auto-retires
     speculative `final-three` and clears `provisional` flags once `status == "final"`.
  4. Pre-upload integrity gate via `check_site_integrity.check_bundle()`: ANY staleness,
     winner disagreement, contradiction, or hardcoded month drift aborts with ZERO uploads.
  5. Sidecar-first upload ordering: `night/<election>.json` uploads LAST so browsers
     never observe a newer `night.json` pointing at older sidecars.

Usage:
  python scripts/night_side/publish_nsw2027_bundle.py \\
      --election nsw2027 --staging-dir C:/night27/stage --stamp 20270327_213000 --dry-run
  python scripts/night_side/publish_nsw2027_bundle.py \\
      --election nsw2027 --snapshot-dir C:/night27/feed --staging-dir C:/night27/stage \\
      --stages-json C:/night27/stages.json --upload --verify-live
"""
from __future__ import annotations

import argparse
import copy
import datetime as dt
import importlib.util
import json
import os
import pathlib
import re
import subprocess
import sys
import time
from typing import Any, Callable


SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
INTEGRITY_PATH = SCRIPT_DIR / "check_site_integrity.py"


def _load_integrity_module():
    spec = importlib.util.spec_from_file_location("check_site_integrity", INTEGRITY_PATH)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Cannot load {INTEGRITY_PATH}")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


integrity = _load_integrity_module()


class BuildStageError(RuntimeError):
    """Raised when any builder subprocess exits non-zero."""


class IntegrityGateError(RuntimeError):
    """Raised when pre-upload or post-upload integrity verification fails."""

    def __init__(self, errors: list[str], phase: str = "pre-upload") -> None:
        self.errors = errors
        self.phase = phase
        msg = f"INTEGRITY GATE FAIL ({phase}, {len(errors)} error(s)):\n" + "\n".join(f"  - {e}" for e in errors)
        super().__init__(msg)


class UploadError(RuntimeError):
    """Raised when an R2 upload fails after retries."""


def r2_keys_for_election(election: str) -> dict[str, str]:
    """Canonical R2 key map matching check_site_integrity.load_live_bundle()."""
    return {
        "night": f"auspol/night/{election}.json",
        "raw": f"auspol/night/raw-{election}.json",
        "tcp_totals": f"auspol/night/tcp-totals-{election}.json",
        "booths": f"auspol/night/booths-{election}.json",
        "final_three": f"auspol/night/final-three-{election}.json",
        "raw_upper": f"auspol/night/raw-upper-house-{election}.json",
        "upper_live": f"auspol/night/upper-house-forecast-live-{election}.json",
        "ws_seats": f"auspol/what-swung/{election}-seats.json",
        "ws_story": f"auspol/what-swung/{election}-story.json",
        "ws_video": "auspol/what-swung/video/video.json",
        "ws_draw": "auspol/what-swung/draw/draw-data.json",
        "ws_vote_flows": f"auspol/what-swung/vote-flows-{election}.json",
    }


def resolve_snapshot_stamp(snapshot_dir: pathlib.Path | None, explicit_stamp: str | None) -> str:
    """Resolve one canonical YYYYMMDD_HHMMSS stamp for the entire publish run."""
    if explicit_stamp:
        return explicit_stamp.strip()
    if snapshot_dir and snapshot_dir.exists():
        files = sorted(
            [p for p in snapshot_dir.rglob("*") if p.is_file()],
            key=lambda p: (p.name, p.stat().st_mtime),
            reverse=True,
        )
        for p in files:
            m = re.search(r"(\d{8}_\d{6})", p.name)
            if m:
                return m.group(1)
        if files:
            mt = dt.datetime.fromtimestamp(files[0].stat().st_mtime)
            return mt.strftime("%Y%m%d_%H%M%S")
    return dt.datetime.now().strftime("%Y%m%d_%H%M%S")


def locate_staged_files(staging_dir: pathlib.Path, election: str) -> dict[str, pathlib.Path]:
    """Locate staged JSON files under either mirrored R2 paths or flat basenames."""
    keys = r2_keys_for_election(election)
    found: dict[str, pathlib.Path] = {}
    for slot, r2_key in keys.items():
        mirrored = staging_dir / r2_key
        flat = staging_dir / pathlib.Path(r2_key).name
        if mirrored.exists():
            found[slot] = mirrored
        elif flat.exists():
            found[slot] = flat
    return found


def run_build_stages(
    stages: list[dict[str, Any]],
    *,
    env: dict[str, str],
    cwd: pathlib.Path,
    runner: Callable[..., subprocess.CompletedProcess] = subprocess.run,
) -> list[dict[str, Any]]:
    """Run builder stages sequentially; abort immediately on the first non-zero exit."""
    results: list[dict[str, Any]] = []
    for idx, st in enumerate(stages, start=1):
        name = str(st.get("name") or f"stage-{idx}")
        cmd = st.get("cmd")
        if not cmd:
            raise BuildStageError(f"Stage {name!r} is missing 'cmd'")
        t0 = time.monotonic()
        use_shell = isinstance(cmd, str)
        proc = runner(
            cmd,
            cwd=str(cwd),
            env=env,
            shell=use_shell,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        elapsed = round(time.monotonic() - t0, 2)
        results.append({"name": name, "returncode": proc.returncode, "elapsed_s": elapsed})
        if proc.returncode != 0:
            tail = ((proc.stderr or "") + "\n" + (proc.stdout or "")).strip()[-600:]
            raise BuildStageError(
                f"Stage {name!r} failed (rc={proc.returncode}, {elapsed}s) -- aborting publish before R2 upload:\n{tail}"
            )
    return results


def infer_lifecycle_status(
    docs: dict[str, dict[str, Any]],
    *,
    expected_seats: int = 93,
    requested: str = "auto",
) -> str:
    """Return canonical lifecycle status: 'live', 'counting_week', or 'final'."""
    if requested in ("live", "counting_week", "final"):
        return requested
    main = docs.get("night") or {}
    night_meta = main.get("night") or {}
    seats = main.get("seats") or []
    all_resolved = (
        len(seats) >= expected_seats
        and all(float(s.get("favourite_prob", (s.get("parties") or [{}])[0].get("win_prob", 0.0))) >= 0.999 for s in seats)
    )
    declared_n = night_meta.get("declared_seats")
    all_declared = (
        (declared_n is not None and int(declared_n) >= expected_seats)
        or (len(seats) >= expected_seats and all(bool(s.get("declared")) for s in seats))
        or bool(night_meta.get("final") is True)
    )
    if all_resolved and all_declared:
        return "final"
    cur = str(night_meta.get("status") or "").strip().lower()
    if cur in ("live", "counting_week"):
        return cur
    if declared_n is not None and int(declared_n) > 0:
        return "counting_week"
    return "live"


def harmonize_bundle(
    docs: dict[str, dict[str, Any]],
    *,
    election: str,
    stamp: str,
    status: str,
) -> dict[str, dict[str, Any]]:
    """Harmonize lifecycle metadata across staged docs without masking stale sidecars."""
    out = copy.deepcopy(docs)
    main = out.get("night")
    if main is None:
        raise IntegrityGateError(["MISSING/INVALID main night/<election>.json"], phase="pre-upload")

    night_meta = main.setdefault("night", {})
    night_meta["status"] = status
    night_meta["final"] = (status == "final")
    if stamp and not night_meta.get("snapshot_stamp"):
        night_meta["snapshot_stamp"] = stamp

    if status == "final":
        for key in ("ws_seats", "ws_story", "ws_video", "ws_draw"):
            if key in out and isinstance(out[key], dict):
                out[key]["provisional"] = False
        # Always retire speculative final-three on final declaration.
        out["final_three"] = {
            "election": election,
            "snapshot_stamp": str(night_meta.get("snapshot_stamp") or stamp),
            "final": True,
            "seats": {},
        }
    return out


def _write_json_atomic(path: pathlib.Path, doc: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_suffix(path.suffix + ".part")
    with open(part, "w", encoding="utf-8") as fh:
        json.dump(doc, fh, separators=(",", ":"))
    os.replace(part, path)


def ordered_upload_plan(
    staged_paths: dict[str, pathlib.Path],
    election: str,
) -> list[tuple[str, str, pathlib.Path]]:
    """Return [(slot, r2_key, local_path), ...] with 'night' ALWAYS uploaded last."""
    keys = r2_keys_for_election(election)
    plan: list[tuple[str, str, pathlib.Path]] = []
    for slot, r2_key in keys.items():
        if slot == "night":
            continue
        if slot in staged_paths:
            plan.append((slot, r2_key, staged_paths[slot]))
    if "night" in staged_paths:
        plan.append(("night", keys["night"], staged_paths["night"]))
    return plan


def upload_to_r2(
    plan: list[tuple[str, str, pathlib.Path]],
    *,
    bucket: str = "inthegame-data",
    cache_control: str = "public, max-age=300",
    retries: int = 3,
    runner: Callable[..., subprocess.CompletedProcess] = subprocess.run,
) -> list[dict[str, Any]]:
    """Upload every staged JSON in sidecar-first order via wrangler; fail fast on error."""
    uploaded: list[dict[str, Any]] = []
    for slot, r2_key, local_path in plan:
        target = f"{bucket}/{r2_key}"
        cmd = [
            "wrangler",
            "r2",
            "object",
            "put",
            target,
            "--file",
            str(local_path),
            "--content-type",
            "application/json",
            "--cache-control",
            cache_control,
            "--remote",
        ]
        ok = False
        last_out = ""
        for attempt in range(1, retries + 1):
            proc = runner(
                cmd,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                shell=(os.name == "nt"),
                cwd=str(local_path.parent),
            )
            combined = (proc.stdout or "") + "\n" + (proc.stderr or "")
            last_out = combined.strip()[-400:]
            if proc.returncode == 0 and ("Upload complete" in combined or not combined.strip()):
                ok = True
                break
            if attempt < retries:
                time.sleep(2 * attempt)
        if not ok:
            raise UploadError(f"R2 upload failed for {slot!r} ({target}) after {retries} tries:\n{last_out}")
        uploaded.append({"slot": slot, "r2_key": target, "bytes": local_path.stat().st_size})
    return uploaded


def publish_bundle(
    *,
    election: str,
    staging_dir: pathlib.Path,
    snapshot_dir: pathlib.Path | None = None,
    stamp: str | None = None,
    stages: list[dict[str, Any]] | None = None,
    requested_status: str = "auto",
    expected_seats: int = 93,
    max_lag_hours: float = 24.0,
    harmonize: bool = True,
    upload: bool = False,
    verify_live: bool = False,
    base_url: str = "https://data.inthegame.blog/",
    bucket: str = "inthegame-data",
    cwd: pathlib.Path | None = None,
    runner: Callable[..., subprocess.CompletedProcess] = subprocess.run,
) -> dict[str, Any]:
    """Execute build -> harmonize -> pre-upload integrity gate -> upload -> live verify."""
    resolved_stamp = resolve_snapshot_stamp(snapshot_dir, stamp)
    work_cwd = cwd or pathlib.Path.cwd()

    stage_results: list[dict[str, Any]] = []
    if stages:
        env = dict(os.environ)
        env["ELECTION"] = election
        env["SNAPSHOT_STAMP"] = resolved_stamp
        env["WS_STAMP"] = resolved_stamp
        env["STAGING_DIR"] = str(staging_dir)
        if snapshot_dir is not None:
            env["SNAPSHOT_DIR"] = str(snapshot_dir)
        if requested_status == "final":
            env["WS_FINAL"] = "1"
        stage_results = run_build_stages(stages, env=env, cwd=work_cwd, runner=runner)

    staged_paths = locate_staged_files(staging_dir, election)
    if "night" not in staged_paths:
        raise IntegrityGateError(
            [f"MISSING required staged night JSON under {staging_dir} (expected {r2_keys_for_election(election)['night']})"],
            phase="pre-upload",
        )

    docs: dict[str, dict[str, Any]] = {}
    for slot, path in staged_paths.items():
        with open(path, encoding="utf-8") as fh:
            docs[slot] = json.load(fh)

    status = infer_lifecycle_status(docs, expected_seats=expected_seats, requested=requested_status)
    if harmonize:
        docs = harmonize_bundle(docs, election=election, stamp=resolved_stamp, status=status)
        keys = r2_keys_for_election(election)
        for slot, doc in docs.items():
            if slot not in staged_paths:
                # e.g. newly retired final_three written alongside night.json
                night_dir = staged_paths["night"].parent
                if staged_paths["night"].as_posix().endswith(keys["night"]):
                    target_path = staging_dir / keys[slot]
                else:
                    target_path = night_dir / pathlib.Path(keys[slot]).name
                staged_paths[slot] = target_path
            _write_json_atomic(staged_paths[slot], doc)

    # Pre-upload integrity gate (zero uploads if any error!)
    errors = integrity.check_bundle(docs, max_lag_hours=max_lag_hours)
    if errors:
        raise IntegrityGateError(errors, phase="pre-upload")

    plan = ordered_upload_plan(staged_paths, election)
    uploaded: list[dict[str, Any]] = []
    if upload:
        uploaded = upload_to_r2(plan, bucket=bucket, runner=runner)
        if verify_live:
            live_docs = integrity.load_live_bundle(election, base_url)
            live_errors = integrity.check_bundle(live_docs, max_lag_hours=max_lag_hours)
            if live_errors:
                raise IntegrityGateError(live_errors, phase="post-upload-live")

    return {
        "election": election,
        "stamp": str((docs["night"].get("night") or {}).get("snapshot_stamp") or resolved_stamp),
        "status": status,
        "final": (status == "final"),
        "stages_run": stage_results,
        "checked_files": len(docs),
        "plan": [{"slot": s, "r2_key": k, "file": str(p), "bytes": p.stat().st_size} for s, k, p in plan],
        "uploaded": uploaded,
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Single fail-fast bundle publisher for NSW 2027 (and auspol elections).")
    ap.add_argument("--election", default="nsw2027", help="Election slug (default: nsw2027)")
    ap.add_argument("--snapshot-dir", type=pathlib.Path, default=None, help="Source feed snapshot directory")
    ap.add_argument("--staging-dir", type=pathlib.Path, required=True, help="Staging directory holding built JSON bundle")
    ap.add_argument("--stamp", default=None, help="Explicit YYYYMMDD_HHMMSS stamp (else inferred from snapshot-dir)")
    ap.add_argument("--stages-json", type=pathlib.Path, default=None, help="Optional JSON file listing [{name, cmd}, ...] build stages")
    ap.add_argument("--status", choices=["auto", "live", "counting_week", "final"], default="auto")
    ap.add_argument("--expected-seats", type=int, default=93, help="Total Legislative Assembly districts (93 for NSW)")
    ap.add_argument("--max-lag-hours", type=float, default=24.0, help="Max allowed sidecar lag behind night.json")
    ap.add_argument("--no-harmonize", action="store_true", help="Do not rewrite lifecycle/final flags before integrity check")
    ap.add_argument("--bucket", default="inthegame-data", help="Cloudflare R2 bucket name")
    ap.add_argument("--base-url", default="https://data.inthegame.blog/", help="Public R2 base URL for --verify-live")
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--dry-run", action="store_true", help="Build + gate + print upload plan without touching R2")
    mode.add_argument("--upload", action="store_true", help="Build + gate + upload to R2")
    ap.add_argument("--verify-live", action="store_true", help="After --upload, re-fetch live R2 bundle and verify 0 errors")
    args = ap.parse_args(argv)

    stages = None
    if args.stages_json:
        with open(args.stages_json, encoding="utf-8") as fh:
            stages = json.load(fh)

    try:
        res = publish_bundle(
            election=args.election,
            staging_dir=args.staging_dir,
            snapshot_dir=args.snapshot_dir,
            stamp=args.stamp,
            stages=stages,
            requested_status=args.status,
            expected_seats=args.expected_seats,
            max_lag_hours=args.max_lag_hours,
            harmonize=not args.no_harmonize,
            upload=args.upload,
            verify_live=args.verify_live,
            base_url=args.base_url,
            bucket=args.bucket,
        )
    except BuildStageError as exc:
        print(f"PUBLISH ABORTED (BUILD): {exc}", file=sys.stderr)
        return 1
    except IntegrityGateError as exc:
        print(f"PUBLISH ABORTED (GATE): {exc}", file=sys.stderr)
        return 2
    except UploadError as exc:
        print(f"PUBLISH ABORTED (UPLOAD): {exc}", file=sys.stderr)
        return 3

    action = "UPLOADED" if args.upload else "DRY-RUN PASS"
    print(
        f"{action} ({res['election']}, status={res['status']}, stamp={res['stamp']}, "
        f"checked={res['checked_files']} files, plan={len(res['plan'])} objects)"
    )
    for item in res["plan"]:
        print(f"  -> {args.bucket}/{item['r2_key']} ({item['bytes']:,} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
