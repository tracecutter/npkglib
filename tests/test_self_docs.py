"""
npkglib.test_self_docs

INTERNAL
Compare freshly compiled self-documentation with reviewed outputs.

:copyright: Copyright (c) 2025 John Fogelin.
:license: MIT, see LICENSE for details.
"""



import os
import shutil
import subprocess
import sys
import warnings
from pathlib import Path

import pytest
from npkglib import diff


ROOT = Path(__file__).resolve().parents[1]
PROJECTIONS = {
    "readme": ROOT / "README.md",
    "sphinx": ROOT / "docs/sphinx/src",
}


def _files(directory: Path) -> dict[Path, bytes]:
    return {path.relative_to(directory): path.read_bytes() for path in directory.rglob("*") if path.is_file()}


def test_self_docs(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    docs_root = tmp_path / "xsym"
    shutil.copytree(ROOT / "docs/xsym", docs_root, ignore=shutil.ignore_patterns("_build", "__pycache__"))
    command = ["xsym", "docs", "--force", "--no-cache", "--docs-root", str(docs_root), *PROJECTIONS]
    result = subprocess.run(
        command,
        cwd=ROOT,
        env={**os.environ, "PYTHONPATH": str(ROOT), "LC_ALL": "C", "COLUMNS": "80"},
        capture_output=True,
        text=True,
        timeout=120,
    )
    assert result.returncode == 0, result.stdout + result.stderr

    strict = os.environ.get("NPKGLIB_STRICT_SELF_DOCS") == "1"
    approve = not strict and os.environ.get("NPKGLIB_APPROVE_SELF_DOCS") == "1"
    mismatches = []
    for backend, reference in PROJECTIONS.items():
        actual = _files(docs_root / "_build" / backend)
        assert actual, f"{backend} generated no artifacts"
        if backend == "readme":
            assert actual.keys() == {Path("README.md")}
            expected = {Path("README.md"): reference.read_bytes()} if reference.is_file() else {}
        else:
            expected = _files(reference)
        for path in sorted(actual.keys() | expected.keys()):
            before, after = expected.get(path), actual.get(path)
            if before == after:
                continue
            label = f"{backend}/{path}"
            action = "added" if before is None else "removed" if after is None else "changed"
            with capsys.disabled():
                print(f"\n{label} ({action})")
                try:
                    left, right = (before or b"").decode("utf-8"), (after or b"").decode("utf-8")
                except UnicodeDecodeError:
                    print("Binary contents differ.")
                else:
                    diff.render(diff.text(left, right), color=sys.stdout.isatty(), split=50)
            mismatches.append(label)
            if approve:
                destination = reference if backend == "readme" else reference / path
                if after is None:
                    destination.unlink()
                else:
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    destination.write_bytes(after)

    if mismatches and not approve:
        message = f"{len(mismatches)} self-doc artifact(s) differ. Review the diff, then run make test-docs-ok."
        if strict:
            pytest.fail(message)
        warnings.warn(message, stacklevel=1)
