#!/usr/bin/env python3
"""Generate structured Markdown release notes for Thorch GitHub releases.

Combines GitHub release-notes/compare metadata (when provided or fetched via `gh`)
with local git history and `manifests/packages.json` PKGBUILD diffs to produce:
  - Categorized changes (PRs and direct commits on main, without branch-merge noise)
  - Updated Thorch package version table
  - Contributor acknowledgements by verified GitHub `@mention` + New Contributors
  - Download, checksum verification, and OTA update instructions
  - Collapsible Build & Kernel Provenance details
  - Full Changelog comparison link
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass, field
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

SHA40_RE = re.compile(r"^[0-9a-f]{40}$")
GITHUB_REMOTE_RE = re.compile(
    r"(?:github\.com[:/])(?P<owner>[A-Za-z0-9_.-]+)/(?P<repo>[A-Za-z0-9_.-]+?)(?:\.git)?$"
)
GITHUB_NOREPLY_RE = re.compile(
    r"^(?:\d+\+)?(?P<login>[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?)@users\.noreply\.github\.com$",
    re.IGNORECASE,
)
MERGE_PR_RE = re.compile(
    r"^Merge pull request #(?P<number>\d+) from (?P<owner>[A-Za-z0-9-]+)/(?P<branch>\S+)"
)
MERGE_BRANCH_RE = re.compile(r"^Merge (?:remote-tracking )?branch\b")
SQUASH_PR_RE = re.compile(r"^(?P<title>.+?)\s+\(#(?P<number>\d+)\)$")
COAUTHOR_RE = re.compile(
    r"(?im)^Co-authored-by:\s*(?P<name>[^<\r\n]+?)\s*<(?P<email>[^>\r\n]+)>\s*$"
)
GEN_NOTES_PR_RE = re.compile(
    r"^\*\s+(?P<title>.+?)\s+by\s+@?(?P<author>[A-Za-z0-9-]+(?:\[bot\])?)\s+in\s+"
    r"(?P<url>https://github\.com/[^/\s]+/[^/\s]+/pull/(?P<number>\d+))\s*$"
)
GEN_NOTES_NEW_CONTRIB_RE = re.compile(
    r"^\*\s+@(?P<author>[A-Za-z0-9-]+(?:\[bot\])?)\s+made their first contribution in\s+"
    r"(?P<url>https://github\.com/[^/\s]+/[^/\s]+/pull/(?P<number>\d+))\s*$"
)
GEN_NOTES_COMPARE_RE = re.compile(
    r"^\*\*Full Changelog\*\*:\s+https://github\.com/[^/\s]+/[^/\s]+/compare/(?P<base>[^\s.]+)\.\.\.(?P<head>\S+)\s*$"
)
VERSION_ASSIGNMENT_RE = re.compile(
    r"(?m)^(epoch|pkgver|pkgrel)=([^\s#]+)\s*(?:#.*)?$"
)
CONVENTIONAL_PREFIX_RE = re.compile(
    r"^(?P<type>[a-zA-Z]+)(?:\((?P<scope>[^)]+)\))?(?P<breaking>!)?:\s*(?P<rest>.+)$"
)

CATEGORY_FEATURES = "Features & Enhancements"
CATEGORY_FIXES = "Fixes & Improvements"
CATEGORY_DOCS = "Documentation"
CATEGORY_BUILD_CI = "Build, CI & Dependencies"
CATEGORY_OTHER = "Other Changes"

CATEGORY_ORDER = (
    CATEGORY_FEATURES,
    CATEGORY_FIXES,
    CATEGORY_DOCS,
    CATEGORY_BUILD_CI,
    CATEGORY_OTHER,
)

GITHUB_CATEGORY_ALIASES = {
    "features & enhancements": CATEGORY_FEATURES,
    "features": CATEGORY_FEATURES,
    "enhancements": CATEGORY_FEATURES,
    "fixes & improvements": CATEGORY_FIXES,
    "bug fixes": CATEGORY_FIXES,
    "fixes": CATEGORY_FIXES,
    "documentation": CATEGORY_DOCS,
    "docs": CATEGORY_DOCS,
    "build, ci & dependencies": CATEGORY_BUILD_CI,
    "dependencies & ci": CATEGORY_BUILD_CI,
    "build, ci & tests": CATEGORY_BUILD_CI,
}

BOT_LOGINS = frozenset(
    {
        "dependabot",
        "dependabot-preview",
        "github-actions",
        "ghost",
        "renovate",
        "web-flow",
    }
)

BUILD_CI_SCOPES = frozenset(
    {
        "build",
        "ci",
        "deps",
        "docker",
        "dockerfile",
        "github",
        "makefile",
        "release",
        "test",
        "tests",
        "workflow",
        "workflows",
    }
)


@dataclass
class ChangeItem:
    title: str
    category: str
    pr_number: int | None = None
    pr_url: str | None = None
    commit_sha: str | None = None
    author_login: str | None = None
    author_name: str | None = None


@dataclass
class NewContributor:
    login: str
    pr_number: int | None = None
    pr_url: str | None = None


@dataclass
class PackageDelta:
    name: str
    scope: str
    old_version: str | None
    new_version: str | None


@dataclass
class GitCommit:
    sha: str
    parents: list[str]
    author_name: str
    author_email: str
    subject: str
    body: str


@dataclass
class ParsedGeneratedNotes:
    prs: dict[int, ChangeItem] = field(default_factory=dict)
    pr_order: list[int] = field(default_factory=list)
    new_contributors: list[NewContributor] = field(default_factory=list)
    inferred_prev_ref: str = ""


def is_bot_login(login: str | None) -> bool:
    if not login:
        return True
    low = login.strip().lower()
    if not low:
        return True
    if low.endswith(("[bot]", "-bot")):
        return True
    return low in BOT_LOGINS


def login_from_noreply(email: str | None) -> str | None:
    if not email:
        return None
    m = GITHUB_NOREPLY_RE.match(email.strip())
    if not m:
        return None
    login = m.group("login")
    return None if is_bot_login(login) else login


def run_cmd(
    args: list[str], cwd: Path | None = None, check: bool = False
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        args,
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        check=check,
    )


def git_output(repo_root: Path, *args: str) -> str | None:
    res = run_cmd(["git", "-C", str(repo_root), *args])
    if res.returncode != 0:
        return None
    return res.stdout


def detect_repo_slug(repo_root: Path) -> str:
    remote = git_output(repo_root, "remote", "get-url", "origin")
    if remote:
        m = GITHUB_REMOTE_RE.search(remote.strip())
        if m:
            return f"{m.group('owner')}/{m.group('repo')}"
    return "thorch-os/thorch"


def resolve_commit_sha(repo_root: Path, ref: str) -> str:
    val = ref.strip()
    if not val:
        return ""
    if SHA40_RE.match(val.lower()):
        return val.lower()
    resolved = git_output(repo_root, "rev-parse", "--verify", f"{val}^{{commit}}")
    if resolved:
        return resolved.strip().lower()
    return val


def format_date(raw: str | None) -> str:
    if not raw:
        return datetime.now(UTC).strftime("%Y-%m-%d")
    s = raw.strip()
    if re.fullmatch(r"\d{8}", s):
        return f"{s[:4]}-{s[4:6]}-{s[6:8]}"
    return s


def format_size(size_bytes: int | None) -> str | None:
    if size_bytes is None or size_bytes < 0:
        return None
    units = ("B", "KiB", "MiB", "GiB", "TiB")
    val = float(size_bytes)
    for unit in units:
        if val < 1024.0 or unit == units[-1]:
            if unit == "B":
                return f"{int(val)} B"
            return f"{val:.2f} {unit}"
        val /= 1024.0
    return f"{size_bytes} B"


def load_json_file(path_str: str | None) -> Any:
    if not path_str:
        return None
    p = Path(path_str)
    if not p.is_file():
        return None
    try:
        return json.loads(p.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None


def load_json_dict(path_str: str | None) -> dict[str, Any] | None:
    data = load_json_file(path_str)
    return data if isinstance(data, dict) else None


def load_json_list(path_str: str | None) -> list[Any] | None:
    data = load_json_file(path_str)
    return data if isinstance(data, list) else None


def fetch_github_json(
    endpoint: str, method: str = "GET", fields: dict[str, str] | None = None
) -> Any:
    if not shutil.which("gh"):
        return None
    cmd = ["gh", "api"]
    if method != "GET":
        cmd.extend(["-X", method])
    cmd.append(endpoint)
    for k, v in (fields or {}).items():
        if v:
            cmd.extend(["-f", f"{k}={v}"])
    res = run_cmd(cmd)
    if res.returncode != 0:
        return None
    try:
        return json.loads(res.stdout)
    except json.JSONDecodeError:
        return None


def select_previous_release(
    releases: list[Any] | None,
    *,
    channel: str,
    current_tag: str,
    manifest_asset: str = "",
) -> dict[str, Any] | None:
    """Pick the most appropriate prior published GitHub release for release notes.

    Excludes drafts and the target tag itself (so same-day reruns diff against
    the prior release rather than against themselves). For nightly releases,
    prefers the latest prerelease carrying `manifest_asset`, falling back to the
    latest prerelease overall when configuration pins (e.g. kernel/ROCKNIX) changed.
    """
    if not releases:
        return None

    candidates: list[dict[str, Any]] = []
    for rel in releases:
        if not isinstance(rel, dict):
            continue
        if rel.get("draft"):
            continue
        tag = str(rel.get("tag_name") or "").strip()
        if not tag or tag == current_tag:
            continue
        is_pre = bool(rel.get("prerelease"))
        if channel == "nightly" and not is_pre:
            continue
        if channel == "stable" and is_pre:
            continue
        candidates.append(rel)

    if not candidates:
        return None

    if channel == "nightly" and manifest_asset:
        for rel in candidates:
            assets = rel.get("assets")
            if isinstance(assets, list) and any(
                isinstance(a, dict) and a.get("name") == manifest_asset for a in assets
            ):
                return rel

    return candidates[0]


def parse_generated_notes(data: dict[str, Any] | None) -> ParsedGeneratedNotes:
    parsed = ParsedGeneratedNotes()
    if not data:
        return parsed
    body = data.get("body")
    if not isinstance(body, str) or not body.strip():
        return parsed

    section = ""
    current_category = ""
    for raw_line in body.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if line.startswith("## "):
            heading = line[3:].strip().lower()
            if heading.startswith("new contributors"):
                section = "new_contributors"
            elif heading.startswith(("what's changed", "whats changed")):
                section = "changes"
                current_category = ""
            else:
                section = "other"
            continue
        if line.startswith("### ") and section == "changes":
            heading = line[4:].strip()
            current_category = GITHUB_CATEGORY_ALIASES.get(heading.lower(), "")
            continue
        if line.startswith("**Full Changelog**:"):
            m_cmp = GEN_NOTES_COMPARE_RE.match(line)
            if m_cmp:
                parsed.inferred_prev_ref = m_cmp.group("base").strip()
            section = "done"
            continue

        if section == "changes":
            m = GEN_NOTES_PR_RE.match(line)
            if m:
                num = int(m.group("number"))
                author = m.group("author").strip()
                author_login = None if is_bot_login(author) else author
                title = clean_pr_title(m.group("title"), num)
                cat = current_category or classify_title(title)
                if num not in parsed.prs:
                    parsed.prs[num] = ChangeItem(
                        title=title,
                        category=cat,
                        pr_number=num,
                        pr_url=m.group("url").strip(),
                        author_login=author_login,
                    )
                    parsed.pr_order.append(num)
        elif section == "new_contributors":
            m = GEN_NOTES_NEW_CONTRIB_RE.match(line)
            if m:
                author = m.group("author").strip()
                if not is_bot_login(author):
                    parsed.new_contributors.append(
                        NewContributor(
                            login=author,
                            pr_number=int(m.group("number")),
                            pr_url=m.group("url").strip(),
                        )
                    )
    return parsed


def clean_pr_title(title: str, pr_number: int | None = None) -> str:
    cleaned = " ".join(title.strip().split())
    if pr_number is not None:
        suffix = f" (#{pr_number})"
        if cleaned.endswith(suffix):
            cleaned = cleaned[: -len(suffix)].rstrip()
    return cleaned


def classify_title(title: str) -> str:
    text = title.strip()
    low = text.lower()

    m = CONVENTIONAL_PREFIX_RE.match(text)
    if m:
        ctype = m.group("type").lower()
        scope = (m.group("scope") or "").strip().lower()
        rest = m.group("rest").strip().lower()
        if ctype in ("doc", "docs"):
            return CATEGORY_DOCS
        if ctype in ("test", "tests", "ci", "build", "chore", "deps"):
            return CATEGORY_BUILD_CI
        if ctype in ("feat", "feature"):
            return CATEGORY_FEATURES
        if ctype in ("fix", "bugfix", "hotfix", "revert"):
            if scope in BUILD_CI_SCOPES:
                return CATEGORY_BUILD_CI
            return CATEGORY_FIXES
        if ctype in ("perf", "refactor"):
            return CATEGORY_FIXES
        # Subsystem-prefixed titles (e.g. "input: opt-in ...", "linux-thorch: rescue ...")
        if ctype in ("input", "kernel", "linux-thorch", "gamepadcalibration", "thorch-inputd"):
            if re.match(r"^(add|opt-in|support|enable|introduce|implement|modernize)\b", rest):
                return CATEGORY_FEATURES
            if re.search(
                r"\b(fix|fixes|fixed|fail|fails|failure|error|deadlock|crash|leak|wait|delay|power.*down|rescue|restore|order|treat|prevent|avoid|correct)\b",
                rest,
            ):
                return CATEGORY_FIXES

    if re.match(r"^(add|implement|introduce|modernize|support|enable|redesign|opt-in)\b", low):
        return CATEGORY_FEATURES
    if re.match(r"^(fix|correct|resolve|prevent|rescue|repair|harden|remove forced|revert)\b", low):
        return CATEGORY_FIXES
    if re.match(r"^(doc|docs|readme|document)\b", low):
        return CATEGORY_DOCS
    if re.match(r"^(bump|update github|ci\b|test\b|tests\b|chore\b)", low):
        return CATEGORY_BUILD_CI

    return CATEGORY_OTHER


def read_git_commits(
    repo_root: Path, rev_range: str, first_parent: bool = False
) -> list[GitCommit] | None:
    cmd = ["log"]
    if first_parent:
        cmd.append("--first-parent")
    cmd.extend(["--format=%H%x1f%P%x1f%an%x1f%ae%x1f%s%x1f%b%x1e", rev_range])
    out = git_output(repo_root, *cmd)
    if out is None:
        return None
    commits: list[GitCommit] = []
    for record in out.split("\x1e"):
        record = record.lstrip("\r\n")
        if not record:
            continue
        parts = record.split("\x1f")
        if len(parts) < 6:
            continue
        sha, parents_raw, aname, aemail, subject, body = parts[:6]
        commits.append(
            GitCommit(
                sha=sha.strip().lower(),
                parents=[p.lower() for p in parents_raw.strip().split() if p],
                author_name=aname.strip(),
                author_email=aemail.strip(),
                subject=subject.strip(),
                body=body.strip(),
            )
        )
    return commits


def extract_compare_maps(
    compare_data: dict[str, Any] | None,
) -> tuple[dict[str, str], dict[str, str], list[GitCommit]]:
    sha_to_login: dict[str, str] = {}
    email_to_login: dict[str, str] = {}
    compare_commits: list[GitCommit] = []

    if not compare_data:
        return sha_to_login, email_to_login, compare_commits

    raw_commits = compare_data.get("commits")
    if not isinstance(raw_commits, list):
        return sha_to_login, email_to_login, compare_commits

    for entry in raw_commits:
        if not isinstance(entry, dict):
            continue
        sha = str(entry.get("sha") or "").strip().lower()
        commit_obj = entry.get("commit") if isinstance(entry.get("commit"), dict) else {}
        author_obj = entry.get("author") if isinstance(entry.get("author"), dict) else {}
        git_author = (
            commit_obj.get("author") if isinstance(commit_obj.get("author"), dict) else {}
        )

        login = author_obj.get("login")
        if isinstance(login, str) and not is_bot_login(login):
            if sha:
                sha_to_login[sha] = login
            email = str(git_author.get("email") or "").strip().lower()
            if email and email != "noreply@github.com":
                email_to_login[email] = login

        msg = str(commit_obj.get("message") or "")
        lines = msg.splitlines()
        subject = lines[0].strip() if lines else ""
        body = "\n".join(lines[1:]).strip() if len(lines) > 1 else ""
        parents = []
        raw_parents = entry.get("parents")
        if isinstance(raw_parents, list):
            for p in raw_parents:
                if isinstance(p, dict) and isinstance(p.get("sha"), str):
                    parents.append(p["sha"].strip().lower())

        if sha:
            compare_commits.append(
                GitCommit(
                    sha=sha,
                    parents=parents,
                    author_name=str(git_author.get("name") or "").strip(),
                    author_email=str(git_author.get("email") or "").strip(),
                    subject=subject,
                    body=body,
                )
            )

    return sha_to_login, email_to_login, compare_commits


def first_parent_from_compare(
    commits: list[GitCommit], head_commit: str
) -> list[GitCommit]:
    by_sha = {c.sha: c for c in commits}
    ordered: list[GitCommit] = []
    cur = head_commit.lower()
    seen: set[str] = set()
    while cur and cur in by_sha and cur not in seen:
        seen.add(cur)
        commit = by_sha[cur]
        ordered.append(commit)
        cur = commit.parents[0] if commit.parents else ""
    if ordered:
        return ordered
    return list(reversed(commits))


def resolve_login(
    sha: str | None,
    email: str | None,
    sha_to_login: dict[str, str],
    email_to_login: dict[str, str],
) -> str | None:
    if sha and sha.lower() in sha_to_login:
        return sha_to_login[sha.lower()]
    if email:
        low = email.strip().lower()
        if low in email_to_login:
            return email_to_login[low]
        noreply = login_from_noreply(low)
        if noreply:
            return noreply
    return None


def infer_pr_author_offline(
    repo_root: Path,
    repo_owner: str,
    merge_commit: GitCommit,
    merge_owner: str,
    sha_to_login: dict[str, str],
    email_to_login: dict[str, str],
) -> tuple[str | None, str | None]:
    # Prefer fork owner if it's a contributor fork (not the repo org itself)
    if merge_owner and merge_owner.lower() != repo_owner.lower() and not is_bot_login(merge_owner):
        return merge_owner, None

    # Otherwise inspect commits brought in by the second parent
    if len(merge_commit.parents) >= 2:
        branch_commits = read_git_commits(
            repo_root, f"{merge_commit.parents[0]}..{merge_commit.parents[1]}"
        )
        if branch_commits:
            for bc in reversed(branch_commits):
                if MERGE_BRANCH_RE.match(bc.subject):
                    continue
                login = resolve_login(bc.sha, bc.author_email, sha_to_login, email_to_login)
                if login:
                    return login, bc.author_name or None
                if bc.author_name:
                    return None, bc.author_name

    login = resolve_login(
        merge_commit.sha, merge_commit.author_email, sha_to_login, email_to_login
    )
    return login, merge_commit.author_name or None


def first_nonempty_line(text: str) -> str:
    for line in text.splitlines():
        s = line.strip()
        if s:
            return s
    return ""


def collect_changes_and_contributors(
    repo_root: Path,
    repo_slug: str,
    prev_commit: str,
    head_commit: str,
    gen_notes: ParsedGeneratedNotes,
    compare_data: dict[str, Any] | None,
    has_gen_notes: bool,
) -> tuple[list[ChangeItem], list[str], list[str], list[NewContributor]]:
    repo_owner = repo_slug.split("/", 1)[0]
    sha_to_login, email_to_login, compare_commits = extract_compare_maps(compare_data)

    first_parent_commits: list[GitCommit] = []
    all_commits: list[GitCommit] = []

    if prev_commit and head_commit and prev_commit != head_commit:
        rev_range = f"{prev_commit}..{head_commit}"
        fp = read_git_commits(repo_root, rev_range, first_parent=True)
        ac = read_git_commits(repo_root, rev_range, first_parent=False)
        if fp is not None and ac is not None:
            first_parent_commits = fp
            all_commits = ac
        elif compare_commits:
            all_commits = compare_commits
            first_parent_commits = first_parent_from_compare(compare_commits, head_commit)
    elif compare_commits:
        all_commits = compare_commits
        first_parent_commits = first_parent_from_compare(compare_commits, head_commit)

    items: list[ChangeItem] = []
    seen_prs: set[int] = set()
    pr_merge_commits: list[tuple[GitCommit, str]] = []

    for commit in reversed(first_parent_commits):
        m_merge = MERGE_PR_RE.match(commit.subject)
        if m_merge:
            pr_num = int(m_merge.group("number"))
            if pr_num in seen_prs:
                continue
            seen_prs.add(pr_num)
            if pr_num in gen_notes.prs:
                pr_item = gen_notes.prs[pr_num]
                items.append(pr_item)
                if pr_item.author_login:
                    pr_merge_commits.append((commit, pr_item.author_login))
            elif not has_gen_notes:
                pr_title = clean_pr_title(
                    first_nonempty_line(commit.body) or commit.subject, pr_num
                )
                author_login, author_name = infer_pr_author_offline(
                    repo_root,
                    repo_owner,
                    commit,
                    m_merge.group("owner"),
                    sha_to_login,
                    email_to_login,
                )
                items.append(
                    ChangeItem(
                        title=pr_title,
                        category=classify_title(pr_title),
                        pr_number=pr_num,
                        pr_url=f"https://github.com/{repo_slug}/pull/{pr_num}",
                        author_login=author_login,
                        author_name=author_name,
                    )
                )
                if author_login:
                    pr_merge_commits.append((commit, author_login))
            continue

        if MERGE_BRANCH_RE.match(commit.subject):
            continue

        m_squash = SQUASH_PR_RE.match(commit.subject)
        if m_squash:
            pr_num = int(m_squash.group("number"))
            if pr_num in seen_prs:
                continue
            seen_prs.add(pr_num)
            if pr_num in gen_notes.prs:
                items.append(gen_notes.prs[pr_num])
            elif not has_gen_notes:
                pr_title = clean_pr_title(m_squash.group("title"), pr_num)
                author_login = resolve_login(
                    commit.sha, commit.author_email, sha_to_login, email_to_login
                )
                items.append(
                    ChangeItem(
                        title=pr_title,
                        category=classify_title(pr_title),
                        pr_number=pr_num,
                        pr_url=f"https://github.com/{repo_slug}/pull/{pr_num}",
                        author_login=author_login,
                        author_name=commit.author_name or None,
                    )
                )
            continue

        # Direct commit on main
        author_login = resolve_login(
            commit.sha, commit.author_email, sha_to_login, email_to_login
        )
        title = " ".join(commit.subject.split())
        items.append(
            ChangeItem(
                title=title,
                category=classify_title(title),
                commit_sha=commit.sha,
                author_login=author_login,
                author_name=commit.author_name or None,
            )
        )

    # Append any PRs returned by GitHub generate-notes not seen on first-parent
    # (e.g., rebase-merged PRs or shallow history).
    for pr_num in gen_notes.pr_order:
        if pr_num not in seen_prs:
            seen_prs.add(pr_num)
            items.append(gen_notes.prs[pr_num])

    # In offline mode (no compare.json), link a PR's single unmapped branch author
    # email to its verified PR login so the contributor is not listed twice.
    for merge_commit, pr_login in pr_merge_commits:
        if len(merge_commit.parents) < 2:
            continue
        branch_commits = read_git_commits(
            repo_root, f"{merge_commit.parents[0]}..{merge_commit.parents[1]}"
        )
        if not branch_commits:
            continue
        unmapped_emails: set[str] = set()
        for bc in branch_commits:
            if MERGE_PR_RE.match(bc.subject) or MERGE_BRANCH_RE.match(bc.subject):
                continue
            if resolve_login(bc.sha, bc.author_email, sha_to_login, email_to_login):
                continue
            low_email = bc.author_email.strip().lower()
            if low_email and low_email != "noreply@github.com":
                unmapped_emails.add(low_email)
        if len(unmapped_emails) == 1:
            email_to_login.setdefault(next(iter(unmapped_emails)), pr_login)

    # Collect all verified GitHub contributor logins (and fallback plain names)
    logins_by_lower: dict[str, str] = {}
    fallback_names: dict[str, str] = {}

    def record_contributor(login: str | None, name: str | None) -> None:
        if login and not is_bot_login(login):
            logins_by_lower.setdefault(login.lower(), login)
        elif name:
            cleaned = name.strip()
            if cleaned and not is_bot_login(cleaned):
                fallback_names.setdefault(cleaned.lower(), cleaned)

    for item in items:
        record_contributor(item.author_login, item.author_name)

    for commit in all_commits:
        login = resolve_login(
            commit.sha, commit.author_email, sha_to_login, email_to_login
        )
        # Skip raw merge-commit author if we already have a verified login for a real commit
        if not MERGE_PR_RE.match(commit.subject) and not MERGE_BRANCH_RE.match(commit.subject):
            record_contributor(login, commit.author_name)
        elif login:
            record_contributor(login, None)

        # Parse Co-authored-by trailers
        for co in COAUTHOR_RE.finditer(commit.body):
            co_name = co.group("name").strip()
            co_email = co.group("email").strip()
            co_login = resolve_login(None, co_email, sha_to_login, email_to_login)
            record_contributor(co_login, co_name)

    for nc in gen_notes.new_contributors:
        record_contributor(nc.login, None)

    verified_logins = sorted(logins_by_lower.values(), key=lambda s: s.lower())
    unlinked_names = [
        n for k, n in sorted(fallback_names.items()) if k not in logins_by_lower
    ]

    # Deduplicate new contributors preserving order
    seen_nc: set[str] = set()
    new_contributors: list[NewContributor] = []
    for nc in gen_notes.new_contributors:
        low = nc.login.lower()
        if low not in seen_nc and not is_bot_login(nc.login):
            seen_nc.add(low)
            new_contributors.append(nc)

    return items, verified_logins, unlinked_names, new_contributors


def parse_pkgbuild_version(text: str) -> str | None:
    vals: dict[str, str] = {}
    for key, raw in VERSION_ASSIGNMENT_RE.findall(text):
        vals[key] = raw.strip("'\"")
    pkgver = vals.get("pkgver", "")
    pkgrel = vals.get("pkgrel", "")
    if not pkgver or not pkgrel:
        return None
    epoch = vals.get("epoch", "0")
    prefix = "" if epoch in ("", "0") else f"{epoch}:"
    return f"{prefix}{pkgver}-{pkgrel}"


def load_manifest_packages(repo_root: Path, ref: str | None) -> dict[str, dict[str, str]]:
    raw_text: str | None = None
    if ref:
        raw_text = git_output(repo_root, "show", f"{ref}:manifests/packages.json")
    if raw_text is None:
        p = repo_root / "manifests" / "packages.json"
        if p.is_file():
            raw_text = p.read_text(encoding="utf-8")
    if not raw_text:
        return {}
    try:
        data = json.loads(raw_text)
    except json.JSONDecodeError:
        return {}
    result: dict[str, dict[str, str]] = {}
    for entry in data.get("packages", []):
        if isinstance(entry, dict) and isinstance(entry.get("name"), str):
            result[entry["name"]] = {
                "path": str(entry.get("path") or f"packages/{entry['name']}"),
                "scope": str(entry.get("scope") or "shared"),
            }
    return result


def pkgbuild_version_at(repo_root: Path, ref: str | None, pkg_path: str) -> str | None:
    rel = f"{pkg_path.rstrip('/')}/PKGBUILD"
    text: str | None = None
    if ref:
        text = git_output(repo_root, "show", f"{ref}:{rel}")
    else:
        p = repo_root / rel
        if p.is_file():
            text = p.read_text(encoding="utf-8")
    if text is None:
        return None
    return parse_pkgbuild_version(text)


def compute_package_deltas(
    repo_root: Path, prev_commit: str, head_commit: str, soc: str
) -> list[PackageDelta]:
    if not prev_commit or not head_commit or prev_commit == head_commit:
        return []
    # Verify both commits exist in git
    if run_cmd(["git", "-C", str(repo_root), "cat-file", "-e", f"{prev_commit}^{{commit}}"]).returncode != 0:
        return []
    if run_cmd(["git", "-C", str(repo_root), "cat-file", "-e", f"{head_commit}^{{commit}}"]).returncode != 0:
        return []

    head_pkgs = load_manifest_packages(repo_root, head_commit)
    prev_pkgs = load_manifest_packages(repo_root, prev_commit)
    if not head_pkgs and not prev_pkgs:
        return []

    ordered_names = list(head_pkgs.keys()) + [
        name for name in prev_pkgs if name not in head_pkgs
    ]

    deltas: list[PackageDelta] = []
    for name in ordered_names:
        head_meta = head_pkgs.get(name)
        prev_meta = prev_pkgs.get(name)
        old_ver = (
            pkgbuild_version_at(repo_root, prev_commit, prev_meta["path"])
            if prev_meta
            else None
        )
        new_ver = (
            pkgbuild_version_at(repo_root, head_commit, head_meta["path"])
            if head_meta
            else None
        )
        if old_ver == new_ver:
            continue
        scope_raw = (head_meta or prev_meta or {}).get("scope", "shared")
        scope_label = soc if scope_raw == "soc" else scope_raw
        deltas.append(
            PackageDelta(
                name=name,
                scope=scope_label,
                old_version=old_ver,
                new_version=new_ver,
            )
        )
    return deltas


def format_change_bullet(item: ChangeItem, repo_slug: str) -> str:
    if item.pr_number is not None:
        ref_url = item.pr_url or f"https://github.com/{repo_slug}/pull/{item.pr_number}"
        ref_text = f"in {ref_url}"
    elif item.commit_sha:
        short = item.commit_sha[:7]
        ref_text = f"in [`{short}`](https://github.com/{repo_slug}/commit/{item.commit_sha})"
    else:
        ref_text = ""

    if item.author_login:
        author_text = f"by @{item.author_login}"
    elif item.author_name:
        author_text = f"by {item.author_name}"
    else:
        author_text = ""

    parts = [f"- {item.title}"]
    if author_text:
        parts.append(author_text)
    if ref_text:
        parts.append(ref_text)
    return " ".join(parts)


def render_release_notes(
    *,
    repo_slug: str,
    tag: str,
    channel: str,
    head_commit: str,
    prev_tag: str,
    prev_commit: str,
    source_ref: str,
    build_date: str,
    soc: str,
    rocknix_ref: str,
    kernel_ref: str,
    root_fstype: str,
    base_snapshot: str,
    builder_image: str,
    asset_name: str,
    checksum_name: str,
    asset_size_bytes: int | None,
    asset_sha256: str,
    kernel_provenance: str,
    summary_note: str,
    items: list[ChangeItem],
    verified_logins: list[str],
    unlinked_names: list[str],
    new_contributors: list[NewContributor],
    package_deltas: list[PackageDelta],
) -> str:
    lines: list[str] = []
    date_fmt = format_date(build_date)
    short_sha = head_commit[:7] if head_commit else ""

    # Intro banner
    if channel == "stable":
        header = f"Stable Thorch release **{tag}** ({date_fmt})"
        if short_sha:
            header += f" built from [`{short_sha}`](https://github.com/{repo_slug}/commit/{head_commit})."
        else:
            header += "."
        lines.append(header)
        lines.append("")
        lines.append(
            "> **Already running Thorch on `stable`?** Update directly on-device via "
            "**Thorch Tools → Updates & Rollback** or `sudo thorch-update`. "
            "New install? Follow the [Install Guide](https://thorch.org/getting-started/install/)."
        )
    else:
        header = f"Automated Thorch nightly build (**{date_fmt}**)"
        if source_ref and short_sha:
            header += f" from `{source_ref}` ([`{short_sha}`](https://github.com/{repo_slug}/commit/{head_commit}))."
        elif short_sha:
            header += f" ([`{short_sha}`](https://github.com/{repo_slug}/commit/{head_commit}))."
        else:
            header += "."
        lines.append(header)
        lines.append("")
        lines.append(
            "> **Already running Thorch on `nightly`?** Update directly on-device via "
            "**Thorch Tools → Updates & Rollback** or `sudo thorch-update` — no reflashing needed. "
            "Flashing fresh? See the [Install Guide](https://thorch.org/getting-started/install/)."
        )

    if summary_note.strip():
        lines.append("")
        lines.append(summary_note.strip())

    # What's Changed
    lines.append("")
    lines.append("## What's Changed")
    lines.append("")

    if items:
        grouped: dict[str, list[ChangeItem]] = {cat: [] for cat in CATEGORY_ORDER}
        for item in items:
            cat = item.category if item.category in grouped else CATEGORY_OTHER
            grouped[cat].append(item)

        non_empty_cats = [cat for cat in CATEGORY_ORDER if grouped[cat]]
        if len(non_empty_cats) == 1 and non_empty_cats[0] == CATEGORY_OTHER:
            for item in grouped[CATEGORY_OTHER]:
                lines.append(format_change_bullet(item, repo_slug))
        else:
            for idx, cat in enumerate(non_empty_cats):
                if idx > 0:
                    lines.append("")
                lines.append(f"### {cat}")
                lines.append("")
                for item in grouped[cat]:
                    lines.append(format_change_bullet(item, repo_slug))
    elif prev_commit and head_commit and prev_commit == head_commit:
        prev_label = f"`{prev_tag}`" if prev_tag else f"`{prev_commit[:7]}`"
        lines.append(
            f"No new commits since {prev_label} (rebuilt image and package set)."
        )
    elif not prev_commit and not prev_tag:
        lines.append("Initial release build.")
    else:
        prev_label = f"`{prev_tag}`" if prev_tag else f"`{prev_commit[:7]}`"
        lines.append(f"No changelog entries detected since {prev_label}.")

    # Updated Packages
    if package_deltas:
        lines.append("")
        lines.append("## Updated Packages")
        lines.append("")
        lines.append("| Package | Scope | Version |")
        lines.append("| --- | --- | --- |")
        for d in package_deltas:
            if d.old_version is None and d.new_version is not None:
                ver_cell = f"`{d.new_version}` *(new)*"
            elif d.new_version is None and d.old_version is not None:
                ver_cell = f"`{d.old_version}` *(removed)*"
            else:
                ver_cell = f"`{d.old_version}` → `{d.new_version}`"
            lines.append(f"| `{d.name}` | `{d.scope}` | {ver_cell} |")

    # Contributors
    if verified_logins or unlinked_names or new_contributors:
        lines.append("")
        lines.append("## Contributors")
        lines.append("")
        mentions = [f"@{login}" for login in verified_logins] + unlinked_names
        if mentions:
            lines.append(
                f"Thank you to everyone who contributed to this release: {', '.join(mentions)}!"
            )
        if new_contributors:
            if mentions:
                lines.append("")
            lines.append("### New Contributors")
            lines.append("")
            for nc in new_contributors:
                if nc.pr_url:
                    lines.append(
                        f"- @{nc.login} made their first contribution in {nc.pr_url}"
                    )
                elif nc.pr_number is not None:
                    lines.append(
                        f"- @{nc.login} made their first contribution in "
                        f"https://github.com/{repo_slug}/pull/{nc.pr_number}"
                    )
                else:
                    lines.append(f"- @{nc.login} made their first contribution!")

    # Downloads & Verification
    if asset_name:
        lines.append("")
        lines.append("## Downloads & Verification")
        lines.append("")
        size_str = format_size(asset_size_bytes)
        image_line = f"- **Image**: `{asset_name}`"
        if size_str:
            image_line += f" ({size_str})"
        lines.append(image_line)
        if checksum_name:
            lines.append(f"- **SHA-256 Checksum File**: `{checksum_name}`")
        if asset_sha256:
            lines.append(f"- **SHA-256**: `{asset_sha256}`")
        lines.append("")
        lines.append("```bash")
        if checksum_name:
            lines.append(f"sha256sum -c {checksum_name}")
        lines.append(f"zstd -d {asset_name}")
        lines.append("```")
        lines.append("")
        lines.append(
            "**Guides & Support**: "
            "[Install on MicroSD](https://thorch.org/getting-started/install/) · "
            "[OpenABL Setup](https://thorch.org/getting-started/openabl/) · "
            "[OTA Updates & Rollback](https://thorch.org/system/ota-and-updates/) · "
            "[Thorch Discord](https://discord.gg/vbmkGaCxdC)"
        )

    # Collapsible Build & Kernel Provenance
    meta_lines: list[str] = []
    if head_commit:
        meta_lines.append(f"- **Commit**: `{head_commit}`")
    if source_ref:
        meta_lines.append(f"- **Source ref**: `{source_ref}`")
    meta_lines.append(f"- **OTA channel**: `{channel}`")
    if rocknix_ref:
        meta_lines.append(f"- **ROCKNIX_REF**: `{rocknix_ref}`")
    if kernel_ref:
        meta_lines.append(f"- **THORCH_KERNEL_REF**: `{kernel_ref}`")
    if root_fstype:
        meta_lines.append(f"- **THORCH_ROOT_FSTYPE**: `{root_fstype}`")
    meta_lines.append(
        f"- **THORCH_BASE_SNAPSHOT**: `{base_snapshot or 'rolling'}`"
    )
    if builder_image:
        meta_lines.append(f"- **Builder**: `{builder_image}`")
    if asset_name:
        meta_lines.append(f"- **Image asset**: `{asset_name}`")

    if meta_lines or kernel_provenance.strip():
        lines.append("")
        lines.append("<details>")
        lines.append("<summary>Build & Kernel Provenance</summary>")
        lines.append("")
        lines.extend(meta_lines)
        if kernel_provenance.strip():
            lines.append("")
            lines.append("### Kernel Provenance")
            lines.append("")
            lines.append("```text")
            lines.append(kernel_provenance.strip())
            lines.append("```")
        lines.append("")
        lines.append("</details>")

    # Full Changelog link
    compare_base = prev_tag or prev_commit
    compare_head = tag or head_commit
    if compare_base and compare_head and compare_base != compare_head:
        lines.append("")
        lines.append(
            f"**Full Changelog**: https://github.com/{repo_slug}/compare/{compare_base}...{compare_head}"
        )

    return "\n".join(lines) + "\n"


def parse_args(argv: list[str]) -> argparse.Namespace:
    default_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", default=str(default_root), help="Path to repository root")
    parser.add_argument("--repo", default="", help="GitHub owner/repo slug (auto-detected if omitted)")
    parser.add_argument("--tag", required=True, help="Target release tag name")
    parser.add_argument(
        "--channel",
        choices=("nightly", "stable"),
        default="nightly",
        help="Release channel (nightly or stable)",
    )
    parser.add_argument("--head-commit", default="HEAD", help="Target commit SHA or ref")
    parser.add_argument("--prev-tag", default="", help="Previous release tag name")
    parser.add_argument("--prev-commit", default="", help="Previous release commit SHA or ref")
    parser.add_argument("--source-ref", default="", help="Source branch/ref name (e.g. main)")
    parser.add_argument("--build-date", default="", help="Build date (YYYYMMDD or YYYY-MM-DD)")
    parser.add_argument("--soc", default="sm8550", help="Target SoC label for package scope")
    parser.add_argument("--rocknix-ref", default="", help="Pinned ROCKNIX commit SHA")
    parser.add_argument("--kernel-ref", default="", help="Pinned kernel ref (e.g. v7.3.5)")
    parser.add_argument("--root-fstype", default="", help="Root filesystem type (btrfs or ext4)")
    parser.add_argument("--base-snapshot", default="", help="Frozen base snapshot ID (empty = rolling)")
    parser.add_argument("--builder-image", default="", help="Pinned Docker builder image reference")
    parser.add_argument("--asset-name", default="", help="Release image archive filename")
    parser.add_argument("--checksum-name", default="", help="Checksum filename (defaults to <asset>.sha256)")
    parser.add_argument("--asset-size-bytes", type=int, default=None, help="Image archive size in bytes")
    parser.add_argument("--asset-sha256", default="", help="SHA-256 digest of the image archive")
    parser.add_argument("--kernel-provenance", default="", help="Path to kernel PROVENANCE file")
    parser.add_argument("--summary-note", default="", help="Optional highlight note placed at the top")
    parser.add_argument(
        "--releases-json",
        default="",
        help="Path to GitHub /releases API JSON list for auto-selecting the previous release",
    )
    parser.add_argument(
        "--manifest-asset",
        default="",
        help="Optional build-manifest asset filename preferred when selecting the previous nightly",
    )
    parser.add_argument("--compare-json", default="", help="Path to GitHub Compare API JSON file")
    parser.add_argument(
        "--generate-notes-json",
        default="",
        help="Path to GitHub /releases/generate-notes API JSON file",
    )
    parser.add_argument(
        "--fetch-github",
        action="store_true",
        help="Fetch missing releases/compare/generate-notes data via `gh api` (falls back cleanly on error)",
    )
    parser.add_argument("--output", default="", help="Write Markdown output to file (default: stdout)")
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    repo_root = Path(args.repo_root).resolve()
    repo_slug = args.repo.strip() or detect_repo_slug(repo_root)

    tag = args.tag.strip()
    head_commit = resolve_commit_sha(repo_root, args.head_commit)
    prev_commit = resolve_commit_sha(repo_root, args.prev_commit) if args.prev_commit else ""
    prev_tag = args.prev_tag.strip()

    if not prev_tag and not prev_commit:
        releases_list = load_json_list(args.releases_json)
        if releases_list is None and args.fetch_github:
            fetched_releases = fetch_github_json(f"repos/{repo_slug}/releases?per_page=100")
            if isinstance(fetched_releases, list):
                releases_list = fetched_releases
        prev_rel = select_previous_release(
            releases_list,
            channel=args.channel,
            current_tag=tag,
            manifest_asset=args.manifest_asset.strip(),
        )
        if prev_rel:
            prev_tag = str(prev_rel.get("tag_name") or "").strip()
            target = str(prev_rel.get("target_commitish") or "").strip().lower()
            resolved_prev = resolve_commit_sha(repo_root, prev_tag) if prev_tag else ""
            if SHA40_RE.match(resolved_prev):
                prev_commit = resolved_prev
            elif SHA40_RE.match(target):
                prev_commit = target

    if not prev_commit and prev_tag:
        resolved_prev = resolve_commit_sha(repo_root, prev_tag)
        if SHA40_RE.match(resolved_prev):
            prev_commit = resolved_prev

    compare_data = load_json_dict(args.compare_json)
    if compare_data is not None and prev_commit:
        base_obj = compare_data.get("base_commit")
        if isinstance(base_obj, dict):
            base_sha = str(base_obj.get("sha") or "").strip().lower()
            if SHA40_RE.match(base_sha) and base_sha != prev_commit:
                compare_data = None
    gen_notes_data = load_json_dict(args.generate_notes_json)

    if args.fetch_github:
        if compare_data is None and prev_commit and head_commit and prev_commit != head_commit:
            fetched_cmp = fetch_github_json(
                f"repos/{repo_slug}/compare/{prev_commit}...{head_commit}"
            )
            if isinstance(fetched_cmp, dict):
                compare_data = fetched_cmp
        if gen_notes_data is None:
            payload: dict[str, str] = {"tag_name": tag}
            if head_commit:
                payload["target_commitish"] = head_commit
            if prev_tag:
                payload["previous_tag_name"] = prev_tag
            fetched_notes = fetch_github_json(
                f"repos/{repo_slug}/releases/generate-notes",
                method="POST",
                fields=payload,
            )
            if isinstance(fetched_notes, dict):
                gen_notes_data = fetched_notes

    has_gen_notes = gen_notes_data is not None
    parsed_gen = parse_generated_notes(gen_notes_data)

    if not prev_tag and parsed_gen.inferred_prev_ref:
        prev_tag = parsed_gen.inferred_prev_ref
        if not prev_commit:
            resolved_prev = resolve_commit_sha(repo_root, prev_tag)
            if SHA40_RE.match(resolved_prev):
                prev_commit = resolved_prev
            if args.fetch_github and compare_data is None and prev_commit and head_commit and prev_commit != head_commit:
                fetched_cmp = fetch_github_json(
                    f"repos/{repo_slug}/compare/{prev_commit}...{head_commit}"
                )
                if isinstance(fetched_cmp, dict):
                    compare_data = fetched_cmp

    items, verified_logins, unlinked_names, new_contributors = (
        collect_changes_and_contributors(
            repo_root=repo_root,
            repo_slug=repo_slug,
            prev_commit=prev_commit,
            head_commit=head_commit,
            gen_notes=parsed_gen,
            compare_data=compare_data,
            has_gen_notes=has_gen_notes,
        )
    )

    package_deltas = compute_package_deltas(
        repo_root=repo_root,
        prev_commit=prev_commit,
        head_commit=head_commit,
        soc=args.soc,
    )

    kernel_provenance = ""
    if args.kernel_provenance:
        prov_path = Path(args.kernel_provenance)
        if prov_path.is_file():
            kernel_provenance = prov_path.read_text(encoding="utf-8", errors="replace")

    asset_name = args.asset_name.strip()
    checksum_name = args.checksum_name.strip()
    if asset_name and not checksum_name:
        checksum_name = f"{asset_name}.sha256"

    markdown = render_release_notes(
        repo_slug=repo_slug,
        tag=args.tag.strip(),
        channel=args.channel,
        head_commit=head_commit,
        prev_tag=prev_tag,
        prev_commit=prev_commit,
        source_ref=args.source_ref.strip(),
        build_date=args.build_date.strip(),
        soc=args.soc.strip() or "sm8550",
        rocknix_ref=args.rocknix_ref.strip(),
        kernel_ref=args.kernel_ref.strip(),
        root_fstype=args.root_fstype.strip(),
        base_snapshot=args.base_snapshot.strip(),
        builder_image=args.builder_image.strip(),
        asset_name=asset_name,
        checksum_name=checksum_name,
        asset_size_bytes=args.asset_size_bytes,
        asset_sha256=args.asset_sha256.strip(),
        kernel_provenance=kernel_provenance,
        summary_note=args.summary_note,
        items=items,
        verified_logins=verified_logins,
        unlinked_names=unlinked_names,
        new_contributors=new_contributors,
        package_deltas=package_deltas,
    )

    if args.output:
        out_path = Path(args.output)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(markdown, encoding="utf-8")
    else:
        sys.stdout.write(markdown)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
