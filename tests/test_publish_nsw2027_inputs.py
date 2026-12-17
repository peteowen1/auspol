"""Unit tests for scripts/publish_nsw2027_inputs.py."""
from __future__ import annotations

import importlib.util
import json
import pathlib
import tarfile

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "scripts" / "publish_nsw2027_inputs.py"
spec = importlib.util.spec_from_file_location("publish_nsw2027_inputs", SCRIPT)
assert spec and spec.loader
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def test_build_bundle_real_repo_produces_valid_93_seat_tarball(tmp_path: pathlib.Path):
    repo_root = pathlib.Path(__file__).resolve().parents[1]
    out_tar = tmp_path / "nsw2027-night-inputs.tar.gz"
    manifest = mod.build_bundle(repo_root, out_tar)

    assert out_tar.is_file()
    assert manifest["n_districts"] == 93
    assert manifest["election_date"] == "2027-03-13"
    assert manifest["derived_counts"]["winners_2023"] == 93
    assert manifest["derived_counts"]["census_rows"] == 93
    assert manifest["derived_counts"]["places_geo"] > 3000
    assert manifest["derived_counts"]["places_with_coords"] > 2500

    with tarfile.open(out_tar, "r:gz") as tf:
        names = set(tf.getnames())
        assert "nsw2027-inputs/winners-2023-nsw.csv" in names
        assert "nsw2027-inputs/places-geo-nsw2027.csv" in names
        assert "nsw2027-inputs/census-nsw2027.csv" in names
        assert "nsw2027-inputs/manifest.json" in names
        assert "output/booths/nsw2023-booth-fp.csv" in names
        assert "output/booths/nsw2023-booth-tcp.csv" in names
        embedded = json.loads(tf.extractfile("nsw2027-inputs/manifest.json").read().decode("utf-8"))
        assert embedded["n_districts"] == 93
        assert len(embedded["files"]) == 14
