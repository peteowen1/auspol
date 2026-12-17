"""Build and publish the versioned `nsw2027-night-inputs` GitHub Release asset.

Packages every static reference input needed for NSW 2027 election-night and
post-election `what-swung` rebuilds into a single reproducible tarball so
re-runs weeks after election day never fail on missing machine-local files.

Derived & verified inside the tarball (all 93 NSW Legislative Assembly districts):
  - nsw2027-inputs/winners-2023-nsw.csv   (from web/nsw2023-results.json)
  - nsw2027-inputs/places-geo-nsw2027.csv (from web/nsw2023-booths.json)
  - nsw2027-inputs/census-nsw2027.csv     (from output/census-features.csv, pair==nsw2027)
  - nsw2027-inputs/manifest.json          (SHA-256 hashes + row/seat counts)

Plus raw booth, transfer, region, and boundary inputs (paths relative to repo root).

Usage:
  python scripts/publish_nsw2027_inputs.py --dry-run
  python scripts/publish_nsw2027_inputs.py --upload
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import hashlib
import json
import pathlib
import subprocess
import sys
import tarfile
import tempfile
from typing import Any


EXPECTED_SEATS = 93
RELEASE_TAG = "nsw2027-night-inputs"
ASSET_NAME = "nsw2027-night-inputs.tar.gz"

REQUIRED_STATIC_FILES = [
    "output/booths/nsw2023-booth-fp.csv",
    "output/booths/nsw2023-booth-tcp.csv",
    "output/booths/nsw2023-booth-exh.csv",
    "output/booths/nsw2019-booth-fp.csv",
    "external/reference/nsw/nsw-district-regions.csv",
    "external/elections/nswec-nsw-transfers.csv",
    "external/elections/nswec-2011-nsw-transfers.csv",
    "web/nsw2023-results.json",
    "web/nsw2023-booths.json",
    "web/nsw2027-districts.topojson",
    "output/minor-candidate-oof-resid-v2.csv",
]


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def build_winners_2023(results_json: pathlib.Path, regions_csv: pathlib.Path, out_csv: pathlib.Path) -> list[dict[str, Any]]:
    """Extract declared 2023 winner + runner-up for all 93 NSW districts."""
    results = json.loads(results_json.read_text(encoding="utf-8"))
    if not isinstance(results, list) or len(results) != EXPECTED_SEATS:
        raise ValueError(f"Expected {EXPECTED_SEATS} districts in {results_json}, got {len(results) if isinstance(results, list) else type(results)}")

    reg_map: dict[str, str] = {}
    with open(regions_csv, encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            d = (r.get("district") or r.get("seat") or "").strip()
            g = (r.get("region") or "").strip()
            if d:
                reg_map[d.lower()] = g

    rows: list[dict[str, Any]] = []
    for entry in results:
        seat = str(entry["seat"]).strip()
        tcp = entry.get("final_two") or entry.get("tcp") or []
        if len(tcp) < 2:
            raise ValueError(f"Seat {seat!r} has <2 TCP candidates in {results_json}")
        ordered = sorted(tcp, key=lambda x: (-float(x.get("votes") or 0), -float(x.get("pct") or 0)))
        w, ru = ordered[0], ordered[1]
        rows.append({
            "district": seat,
            "region": reg_map.get(seat.lower(), ""),
            "winner_2023": w.get("party") or "",
            "winner_candidate_2023": w.get("candidate") or "",
            "winner_votes_2023": int(w.get("votes") or 0),
            "winner_pct_2023": round(float(w.get("pct") or 0.0), 2),
            "runner_up_2023": ru.get("party") or "",
            "runner_up_candidate_2023": ru.get("candidate") or "",
            "runner_up_votes_2023": int(ru.get("votes") or 0),
            "runner_up_pct_2023": round(float(ru.get("pct") or 0.0), 2),
        })
    rows.sort(key=lambda r: r["district"])
    out_csv.parent.mkdir(parents=True, exist_ok=True)
    with open(out_csv, "w", encoding="utf-8", newline="") as fh:
        wr = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
        wr.writeheader()
        wr.writerows(rows)
    return rows


def build_places_geo(booths_json: pathlib.Path, out_csv: pathlib.Path) -> list[dict[str, Any]]:
    """Extract all NSW 2023 polling places & coordinates for NSW 2027 booth matching."""
    booths = json.loads(booths_json.read_text(encoding="utf-8"))
    if not isinstance(booths, dict) or len(booths) != EXPECTED_SEATS:
        raise ValueError(f"Expected {EXPECTED_SEATS} districts in {booths_json}, got {len(booths) if isinstance(booths, dict) else type(booths)}")
    rows: list[dict[str, Any]] = []
    for district in sorted(booths.keys()):
        for item in booths[district]:
            if item.get("type") == "subtotal":
                continue
            rows.append({
                "district": district,
                "booth": item.get("booth") or "",
                "type": item.get("type") or "",
                "venue": item.get("venue") or "",
                "address": item.get("address") or "",
                "lat": "" if item.get("lat") is None else item["lat"],
                "lon": "" if item.get("lon") is None else item["lon"],
            })
    out_csv.parent.mkdir(parents=True, exist_ok=True)
    with open(out_csv, "w", encoding="utf-8", newline="") as fh:
        wr = csv.DictWriter(fh, fieldnames=["district", "booth", "type", "venue", "address", "lat", "lon"])
        wr.writeheader()
        wr.writerows(rows)
    return rows


def build_census_nsw2027(census_csv: pathlib.Path, out_csv: pathlib.Path) -> list[dict[str, Any]]:
    """Extract the 93 NSW 2027 district Census rows from output/census-features.csv."""
    with open(census_csv, encoding="utf-8") as fh:
        rd = csv.DictReader(fh)
        fieldnames = list(rd.fieldnames or [])
        rows = [r for r in rd if (r.get("pair") or "").strip().lower() == "nsw2027"]
    if len(rows) != EXPECTED_SEATS:
        raise ValueError(f"Expected {EXPECTED_SEATS} nsw2027 rows in {census_csv}, got {len(rows)}")
    rows.sort(key=lambda r: r.get("seat") or "")
    out_csv.parent.mkdir(parents=True, exist_ok=True)
    with open(out_csv, "w", encoding="utf-8", newline="") as fh:
        wr = csv.DictWriter(fh, fieldnames=fieldnames)
        wr.writeheader()
        wr.writerows(rows)
    return rows


def build_bundle(repo_root: pathlib.Path, out_tar: pathlib.Path) -> dict[str, Any]:
    """Assemble and verify nsw2027-night-inputs.tar.gz with SHA-256 manifest."""
    missing = [rel for rel in REQUIRED_STATIC_FILES if not (repo_root / rel).is_file() or (repo_root / rel).stat().st_size == 0]
    census_src = repo_root / "output/census-features.csv"
    if not census_src.is_file():
        missing.append("output/census-features.csv")
    if missing:
        raise FileNotFoundError("Missing required NSW 2027 input file(s): " + ", ".join(missing))

    with tempfile.TemporaryDirectory(prefix="nsw2027_inputs_") as td:
        tdir = pathlib.Path(td)
        derived_dir = tdir / "nsw2027-inputs"
        winners = build_winners_2023(
            repo_root / "web/nsw2023-results.json",
            repo_root / "external/reference/nsw/nsw-district-regions.csv",
            derived_dir / "winners-2023-nsw.csv",
        )
        places = build_places_geo(
            repo_root / "web/nsw2023-booths.json",
            derived_dir / "places-geo-nsw2027.csv",
        )
        census = build_census_nsw2027(
            census_src,
            derived_dir / "census-nsw2027.csv",
        )

        # Verify seat-name coherence across all 3 derived tables
        w_seats = {r["district"] for r in winners}
        p_seats = {r["district"] for r in places}
        c_seats = {r["seat"] for r in census}
        if w_seats != p_seats or w_seats != c_seats:
            raise ValueError(
                f"Seat mismatch across derived tables: winners={len(w_seats)}, places={len(p_seats)}, census={len(c_seats)}"
            )

        entries: list[tuple[str, pathlib.Path]] = [
            ("nsw2027-inputs/winners-2023-nsw.csv", derived_dir / "winners-2023-nsw.csv"),
            ("nsw2027-inputs/places-geo-nsw2027.csv", derived_dir / "places-geo-nsw2027.csv"),
            ("nsw2027-inputs/census-nsw2027.csv", derived_dir / "census-nsw2027.csv"),
        ]
        for rel in REQUIRED_STATIC_FILES:
            entries.append((rel, repo_root / rel))

        manifest = {
            "release_tag": RELEASE_TAG,
            "election": "nsw2027",
            "election_date": "2027-03-13",
            "built_at_utc": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "n_districts": EXPECTED_SEATS,
            "derived_counts": {
                "winners_2023": len(winners),
                "places_geo": len(places),
                "places_with_coords": sum(1 for r in places if r["lat"] != "" and r["lon"] != ""),
                "census_rows": len(census),
            },
            "files": [
                {"path": arc, "bytes": p.stat().st_size, "sha256": sha256_file(p)}
                for arc, p in entries
            ],
        }
        manifest_path = derived_dir / "manifest.json"
        manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
        entries.append(("nsw2027-inputs/manifest.json", manifest_path))

        out_tar.parent.mkdir(parents=True, exist_ok=True)
        with tarfile.open(out_tar, "w:gz") as tf:
            for arc, p in entries:
                tf.add(p, arcname=arc)

    manifest["tarball"] = str(out_tar)
    manifest["tarball_bytes"] = out_tar.stat().st_size
    manifest["tarball_sha256"] = sha256_file(out_tar)
    return manifest


def upload_release(repo: str, out_tar: pathlib.Path, manifest: dict[str, Any]) -> None:
    """Create or update the `nsw2027-night-inputs` GitHub Release."""
    chk = subprocess.run(
        ["gh", "release", "view", RELEASE_TAG, "--repo", repo],
        capture_output=True, text=True,
    )
    notes = (
        f"Versioned static election-night & post-election (`what-swung`) inputs for **NSW 2027 (Saturday 13 March 2027)**.\n\n"
        f"- Districts: **{manifest['n_districts']}** (all 93 Legislative Assembly seats verified across 2023 winners, polling places, and Census features)\n"
        f"- Polling places: **{manifest['derived_counts']['places_geo']:,}** ({manifest['derived_counts']['places_with_coords']:,} with coordinates)\n"
        f"- Files bundled: **{len(manifest['files'])}** (`{manifest['tarball_bytes']:,}` bytes, SHA-256 `{manifest['tarball_sha256'][:16]}...`)\n"
    )
    if chk.returncode != 0:
        r = subprocess.run(
            ["gh", "release", "create", RELEASE_TAG, str(out_tar), "--repo", repo,
             "--title", "NSW 2027 Election-Night & What-Swung Inputs", "--notes", notes],
            capture_output=True, text=True,
        )
        if r.returncode != 0:
            raise RuntimeError(f"gh release create failed: {r.stderr or r.stdout}")
    else:
        r = subprocess.run(
            ["gh", "release", "upload", RELEASE_TAG, str(out_tar), "--repo", repo, "--clobber"],
            capture_output=True, text=True,
        )
        if r.returncode != 0:
            raise RuntimeError(f"gh release upload failed: {r.stderr or r.stdout}")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Build and publish nsw2027-night-inputs GitHub Release.")
    ap.add_argument("--repo-root", type=pathlib.Path, default=pathlib.Path(__file__).resolve().parents[1])
    ap.add_argument("--repo", default="peteowen1/auspol", help="GitHub repo slug")
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / ASSET_NAME)
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--dry-run", action="store_true", help="Build and validate bundle locally without uploading")
    mode.add_argument("--upload", action="store_true", help="Build, validate, and publish to GitHub Releases")
    args = ap.parse_args(argv)

    manifest = build_bundle(args.repo_root, args.out)
    print(
        f"NSWIN1  built {args.out} ({manifest['tarball_bytes']:,} bytes, {len(manifest['files'])} files, "
        f"{manifest['n_districts']} seats, {manifest['derived_counts']['places_geo']} places, "
        f"{manifest['derived_counts']['places_with_coords']} geocoded)"
    )
    if args.upload:
        upload_release(args.repo, args.out, manifest)
        print(f"NSWIN2  published release {RELEASE_TAG} on {args.repo}")
    else:
        print("NSWIN1  dry-run only (pass --upload to publish)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
