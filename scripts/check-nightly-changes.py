#!/usr/bin/env python3
"""Decide whether a nightly build has publishable changes since the previous nightly.

Fail-open by design:
- Unknown/new paths default to publishable so new build inputs are never silently skipped.
- Missing/invalid previous commit, unavailable compare payloads, non-linear history,
  or truncated GitHub Compare API file lists (>=300 files) all return changed=True.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys
from typing import Any

SHA40_RE = re.compile(r"^[0-9a-f]{40}$")

# Paths guaranteed not to alter the built Thorch image or built packages.
NON_PUBLISHABLE_PREFIXES = (
    "docs/",
    "tests/",
)

NON_PUBLISHABLE_EXACT = frozenset(
    {
        "LICENSE",
        ".gitignore",
        ".gitattributes",
        ".editorconfig",
        ".dockerignore",
        # Nightly pulls the builder image by pinned digest in .github/workflows/nightly.yml,
        # so Dockerfile edits do not change nightly output until that digest is updated.
        "Dockerfile",
        # Local/CI verification and audit tooling that do not alter nightly build/OTA outputs.
        "scripts/audit-release.sh",
        "scripts/check-nightly-changes.py",
        "scripts/check-thorch-image.sh",
        "scripts/ci.sh",
        "scripts/doctor.sh",
        "scripts/generate-release-notes.py",
        "scripts/snapshot-base.sh",
        "scripts/test-rust-components.sh",
        "scripts/write-image.sh",
    }
)

# Within .github/, only nightly.yml itself affects nightly builds (e.g. THORCH_BUILDER_DIGEST).
PUBLISHABLE_GITHUB_EXACT = frozenset({".github/workflows/nightly.yml"})

# GitHub Compare API caps the returned files array at 300 entries.
GITHUB_COMPARE_MAX_FILES = 300


def is_publishable_path(path: str) -> bool:
    """Return True if a repository-relative path can affect nightly image/package outputs."""
    norm = path
    while norm.startswith("./"):
        norm = norm[2:]
    norm = norm.lstrip("/")
    if not norm:
        return True
    if norm in NON_PUBLISHABLE_EXACT:
        return False
    if any(norm.startswith(prefix) for prefix in NON_PUBLISHABLE_PREFIXES):
        return False
    # Top-level Markdown docs (README.md, CONTRIBUTING.md, NOTICE.md, SECURITY.md, etc.)
    if "/" not in norm and norm.lower().endswith(".md"):
        return False
    if norm.startswith(".github/"):
        return norm in PUBLISHABLE_GITHUB_EXACT
    return True


def evaluate(
    prev_commit: str,
    head_commit: str,
    compare_data: dict[str, Any] | None,
) -> dict[str, Any]:
    prev = prev_commit.strip().lower()
    head = head_commit.strip().lower()

    if not SHA40_RE.match(head):
        return {
            "changed": True,
            "reason": "invalid-head-commit",
            "publishable_files": [],
            "ignored_files": [],
        }
    if not SHA40_RE.match(prev):
        return {
            "changed": True,
            "reason": "missing-prev-commit",
            "publishable_files": [],
            "ignored_files": [],
        }
    if prev == head:
        return {
            "changed": False,
            "reason": "same-commit",
            "publishable_files": [],
            "ignored_files": [],
        }
    if not isinstance(compare_data, dict):
        return {
            "changed": True,
            "reason": "compare-api-unavailable",
            "publishable_files": [],
            "ignored_files": [],
        }

    status = compare_data.get("status")
    if status == "identical":
        return {
            "changed": False,
            "reason": "identical-tree",
            "publishable_files": [],
            "ignored_files": [],
        }
    if status != "ahead":
        return {
            "changed": True,
            "reason": f"non-linear-history:{status or 'unknown'}",
            "publishable_files": [],
            "ignored_files": [],
        }

    files = compare_data.get("files")
    if not isinstance(files, list):
        return {
            "changed": True,
            "reason": "compare-missing-files",
            "publishable_files": [],
            "ignored_files": [],
        }

    if len(files) >= GITHUB_COMPARE_MAX_FILES:
        return {
            "changed": True,
            "reason": "compare-truncated",
            "publishable_files": [],
            "ignored_files": [],
        }

    total_commits = compare_data.get("total_commits")
    if len(files) == 0:
        if isinstance(total_commits, int) and total_commits >= 250:
            return {
                "changed": True,
                "reason": "compare-commits-truncated",
                "publishable_files": [],
                "ignored_files": [],
            }
        return {
            "changed": False,
            "reason": "empty-tree-diff",
            "publishable_files": [],
            "ignored_files": [],
        }

    publishable: list[str] = []
    ignored: list[str] = []
    for entry in files:
        if not isinstance(entry, dict):
            return {
                "changed": True,
                "reason": "compare-malformed-entry",
                "publishable_files": [],
                "ignored_files": [],
            }
        candidate_paths: list[str] = []
        filename = entry.get("filename")
        if not isinstance(filename, str) or not filename:
            return {
                "changed": True,
                "reason": "compare-missing-filename",
                "publishable_files": [],
                "ignored_files": [],
            }
        candidate_paths.append(filename)
        prev_name = entry.get("previous_filename")
        if isinstance(prev_name, str) and prev_name:
            candidate_paths.append(prev_name)

        if any(is_publishable_path(p) for p in candidate_paths):
            publishable.append(filename)
        else:
            ignored.append(filename)

    if publishable:
        return {
            "changed": True,
            "reason": "publishable-changes",
            "publishable_files": sorted(set(publishable)),
            "ignored_files": sorted(set(ignored)),
        }

    return {
        "changed": False,
        "reason": "non-publishable-only",
        "publishable_files": [],
        "ignored_files": sorted(set(ignored)),
    }


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prev-commit", default="", help="Previous nightly commit SHA")
    parser.add_argument("--head-commit", required=True, help="Current HEAD commit SHA")
    parser.add_argument(
        "--compare-json",
        default="",
        help="Path to GitHub Compare API JSON response (optional/missing fails open)",
    )
    args = parser.parse_args(argv)

    compare_data: dict[str, Any] | None = None
    if args.compare_json:
        compare_path = pathlib.Path(args.compare_json)
        if compare_path.is_file():
            try:
                loaded = json.loads(compare_path.read_text(encoding="utf-8"))
                if isinstance(loaded, dict):
                    compare_data = loaded
            except (OSError, json.JSONDecodeError):
                compare_data = None

    result = evaluate(args.prev_commit, args.head_commit, compare_data)
    print(json.dumps(result, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
