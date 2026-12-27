#!/usr/bin/env python3
"""
==============================================================================
MODULE: Release Changelog Builder
DESCRIPTION:
Aggregates every commit between the previous release tag and the current one,
groups them by Conventional Commits type, and emits a markdown changelog block
that goes above the platform install instructions on the GitHub release page.

FEATURES & RATIONALE:
1. Unified across channels: the only thing that changes between dev pushes
        and main releases is the "previous tag" lookup; the rest of the rendering
        logic is identical so both channels produce comparable changelogs.
2. Body inclusion: each commit's body is rendered indented under its bullet
        so the rationale the developer wrote in the commit message surfaces on
        the release page — no need to click each commit to read why something
        changed.
3. Conventional Commits grouping: commits sort into Features / Fix /
        Performance / Refactoring / Style / Documentation / Tests / Chores in a
        fixed order so the reader scanning for value sees Features first.
4. Highlights first: the hand-written notes of HIGHLIGHTS_FILE that
        the previous release did not have open the changelog. They are compared by
        text, so a merge that moves or reorders lines repeats none.
5. Robustness: pure Python, no bash escape gymnastics. Replaces the previous
        bash implementation that surfaced quoting and ``set -e`` failure modes
        on the GitHub Actions runner.
==============================================================================
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated path projection)

# The GitHub host is declared once in the shared identifiers data.
_IDENTIFIERS = REPO_ROOT / rel("ergoptia.shared", "core", "text", "data", "identifiers.py")
sys.path.insert(0, str(_IDENTIFIERS.parent))
_bytecode_default = sys.dont_write_bytecode
sys.dont_write_bytecode = True  # a cache beside the shared data would ship in the bundles
from identifiers import HOSTS  # noqa: E402

sys.dont_write_bytecode = _bytecode_default


# ============================================
# ============================================
# ======= 1/ Constants =======================
# ============================================
# ============================================

# Conventional Commits type → human heading. Order matches the section order
# the user wants the changelog to read in: features first (most visible to
# the reader who is here for what's new), then fixes, then the rest.
TYPES = ["feat", "fix", "perf", "refactor", "style", "docs", "test", "chore"]

HEADINGS = {
    "feat": "Features",
    "fix": "Fix",
    "perf": "Performance",
    "refactor": "Refactoring",
    "style": "Style",
    "docs": "Documentation",
    "test": "Tests",
    "chore": "Chores",
}

# The hand-written notes: the list items under its last heading.
HIGHLIGHTS_FILE = rel("docs", "release-highlights.md")
HIGHLIGHTS_HEADING = "## Notes"

# Pattern: ``type(scope)?!?: subject``. Captures type, scope (without parens),
# breaking-change marker, and the rest of the subject.
TYPE_RE = re.compile(r"^([a-z]+)(?:\(([^)]+)\))?(!)?:\s+(.+)$")

# GitHub API hard cap for release body length.
# The workflow wraps the changelog in ~15 000 characters of download,
# installation and qualification text (v1.0.2: more than 10 000, so a
# 115 000-character changelog made the API refuse the whole body); keep a
# margin that also absorbs longer qualification notes.
GITHUB_RELEASE_BODY_LIMIT = 125_000
CHANGELOG_MAX_CHARS = GITHUB_RELEASE_BODY_LIMIT - 30_000

# Tool attribution lines. Project rule forbids AI / bot credits, and a
# Claude-Session trailer links a private agent session that must never reach a
# public release page, so any such line is stripped from the rendered body.
TOOL_ATTRIBUTION_RE = re.compile(
    r"^\s*(?:Co-Authored-By|Claude-Session):|https?://claude\.ai/code/session_",
    re.IGNORECASE,
)


# =============================================
# =============================================
# ======= 2/ Git helpers ======================
# =============================================
# =============================================


# The tag form of a fast prerelease (the fast prerelease plan, fast-prerelease-plan.sh).
FAST_TAG_GLOB = "v*-dev.*.fast.*"
# The tags of the releases; the remap runtime and the seeds of the tests have others.
RELEASE_TAG_GLOB = "v*"


def run_git(*args: str) -> str:
    """Run a git command and return its stdout. Returns "" on failure."""
    try:
        return subprocess.check_output(
            ("git",) + args,
            stderr=subprocess.DEVNULL,
            text=True,
        )
    except subprocess.CalledProcessError:
        return ""


def previous_tag(event: str, current_tag: str) -> str | None:
    """Resolve the previous release tag based on the workflow event.

    - ``push`` (dev pushes): most recent release tag, dev or main, reachable
            from the parent of HEAD — so a dev release covers every commit since
            the last dev OR main release, whichever was newer. A build of the
            remap runtime or a seed of the tests has a tag too, and no release.
    - otherwise (release / workflow_dispatch on a vX.Y.Z): most recent
            ``vX.Y.Z`` tag excluding the current one.

    Returns ``None`` when no prior tag exists (first release ever).
    """
    if event == "push":
        # A fast prerelease (vX.Y.Z-dev.N.fast.M) skipped the full CI and is
        # no release of a channel: the next dev or main release still lists
        # every commit since the previous channel release.
        tag = run_git(
            "describe",
            "--tags",
            "--abbrev=0",
            f"--match={RELEASE_TAG_GLOB}",
            f"--exclude={FAST_TAG_GLOB}",
            "HEAD^",
        ).strip()
        return tag or None

    # Stable channel: sorted SemVer tags, drop the current one, take the head.
    listed = run_git("tag", "--list", "v[0-9]*.[0-9]*.[0-9]*", "--sort=-v:refname")
    for raw in listed.splitlines():
        line = raw.strip()
        if line and line != current_tag:
            return line
    return None


def highlights_base(event: str, current_tag: str) -> str | None:
    """The release whose readers have already seen the highlights.

    A stable release answers to the last stable one: its readers never saw the
    dev prereleases in between. Any other release follows ``previous_tag``.
    """
    if "-" in current_tag:
        return previous_tag(event, current_tag)
    return (
        run_git(
            "describe",
            "--tags",
            "--abbrev=0",
            f"--match={RELEASE_TAG_GLOB}",
            "--exclude=*-*",
            "HEAD^",
        ).strip()
        or None
    )


def highlight_notes(text: str) -> list[str]:
    """The notes of one version of the highlights file, spacing aside."""
    _, _, notes = text.partition(f"\n{HIGHLIGHTS_HEADING}\n")
    return [" ".join(line[2:].split()) for line in notes.splitlines() if line.startswith("- ")]


def new_highlights(base: str | None, revision: str) -> list[str]:
    """The notes of ``revision`` whose text ``base`` did not have, once each."""
    seen = set(highlight_notes(run_git("show", f"{base}:{HIGHLIGHTS_FILE}"))) if base else set()
    notes = []
    for note in highlight_notes(run_git("show", f"{revision}:{HIGHLIGHTS_FILE}")):
        if note not in seen:
            seen.add(note)
            notes.append(note)
    return notes


def collect_commits(prev_tag: str, current_tag: str) -> list[dict[str, str]]:
    """Return one dict per commit in ``prev_tag..current_tag`` with
    ``sha`` / ``subject`` / ``body``. Uses ASCII unit / record separators so
    commit bodies containing newlines, tabs, parentheses or quotes survive
    the shell parsing unscathed.
    """
    fmt = "%H%x1f%s%x1f%b%x1e"
    out = run_git(
        "log",
        f"{prev_tag}..{current_tag}",
        "--no-merges",
        f"--pretty=format:{fmt}",
    )
    commits: list[dict[str, str]] = []
    for record in out.split("\x1e"):
        record = record.strip("\n")
        if not record:
            continue
        parts = record.split("\x1f", 2)
        if len(parts) < 3:
            continue
        sha, subject, body = parts
        commits.append({"sha": sha, "subject": subject, "body": body})
    return commits


# ====================================================
# ====================================================
# ======= 3/ Rendering helpers ========================
# ====================================================
# ====================================================


def clean_body(body: str) -> str:
    """Drop tool attribution lines, strip leading / trailing blank lines,
    then indent every remaining line by 2 spaces so it renders as prose under
    its parent bullet in markdown.
    """
    lines = body.splitlines()
    # Strip tool attribution (project rule: no AI / bot credits, no session links).
    lines = [ln for ln in lines if not TOOL_ATTRIBUTION_RE.search(ln)]
    # Strip leading blanks.
    while lines and not lines[0].strip():
        lines.pop(0)
    # Strip trailing blanks.
    while lines and not lines[-1].strip():
        lines.pop()
    if not lines:
        return ""
    return "\n".join("  " + ln for ln in lines)


def classify(commit: dict[str, str]) -> tuple[str | None, str]:
    """Return ``(type, bullet_line)``. ``type`` is ``None`` for commits whose
    subject does not match the Conventional Commits pattern — those land in
    the ``Other`` section so nothing silently disappears.
    """
    m = TYPE_RE.match(commit["subject"])
    if not m:
        return None, f"- {commit['subject']}"
    ctype, scope, breaking, rest = m.groups()
    # Capitalize first letter of subject
    rest = rest[0].upper() + rest[1:] if rest else rest
    if breaking:
        if scope:
            label = f"**⚠️ {scope.capitalize()}: {rest}**"
        else:
            label = f"**⚠️ {rest}**"
    else:
        if scope:
            label = f"**{scope.capitalize()}: {rest}**"
        else:
            label = f"**{rest}**"
    return ctype, f"- {label}"


def render(
    prev_tag: str | None, commits: list[dict[str, str]], highlights: list[str] | None = None
) -> str:
    """Compose the full changelog markdown block."""
    groups: dict[str, list[str]] = defaultdict(list)
    other: list[str] = []
    for commit in commits:
        ctype, bullet = classify(commit)
        body_block = clean_body(commit["body"])
        entry = bullet + (("\n" + body_block) if body_block else "")
        if ctype and ctype in HEADINGS:
            groups[ctype].append(entry)
        else:
            other.append(entry)

    repo = os.environ.get("GITHUB_REPOSITORY", "")
    out_lines: list[str] = ["## Changelog", ""]
    if prev_tag:
        out_lines.append(
            f"_Commits since [`{prev_tag}`](https://{HOSTS['github']}/{repo}/releases/tag/{prev_tag})._"
        )
        out_lines.append("")

    if highlights:
        out_lines.extend(["### Highlights", ""])
        out_lines.extend(f"- {note}" for note in highlights)
        out_lines.append("")

    for t in TYPES:
        entries = groups.get(t)
        if not entries:
            continue
        out_lines.append(f"### {HEADINGS[t]}")
        out_lines.append("")
        out_lines.extend(entries)

    if other:
        out_lines.append("### Other")
        out_lines.append("")
        out_lines.extend(other)

    out_lines.append("---")
    out_lines.append("")
    return "\n".join(out_lines)


def truncate_changelog(text: str, max_chars: int) -> str:
    """Clip the changelog at the last newline before max_chars and append a note.

    The GitHub Releases API rejects bodies longer than 125 000 characters.
    Truncating at word/line boundaries keeps the markdown valid.
    """
    if len(text) <= max_chars:
        return text
    cutoff = text.rfind("\n", 0, max_chars)
    if cutoff < 0:
        cutoff = max_chars
    note = "\n\n> _(Changelog truncated — too many commits to display in full on this release page.)_\n\n---\n\n"
    return text[:cutoff] + note


def render_first_release(sha: str) -> str:
    """Fallback when no prior tag exists — surface the single commit's title
    and body verbatim so the release page is never empty.
    """
    subject = run_git("log", "-1", "--pretty=format:%s", sha).strip()
    body = run_git("log", "-1", "--pretty=format:%b", sha).strip()
    out = ["## Changelog", "", f"### {subject}", ""]
    if body:
        out.append(body)
        out.append("")
    out.append("---")
    out.append("")
    return "\n".join(out)


# ======================================
# ======================================
# ======= 4/ Entry point ===============
# ======================================
# ======================================


def main() -> int:
    event = os.environ.get("EVENT", "")
    tag = os.environ.get("TAG", "")
    sha = os.environ.get("SHA", "")

    prev_tag = previous_tag(event, tag)
    if not prev_tag:
        sys.stdout.write(render_first_release(sha))
        return 0

    # Use SHA instead of TAG as the end revision: the tag is created via the
    # GitHub API just before this script runs and is not fetched into the local
    # clone, so ``git log prev..TAG`` silently returns nothing. SHA is always
    # present (it's the checkout ref), so the range resolves correctly.
    end_rev = sha if sha else tag
    commits = collect_commits(prev_tag, end_rev)
    if not commits:
        # No commits in range — emit an empty block so the concatenation is a no-op.
        return 0

    highlights = new_highlights(highlights_base(event, tag), end_rev)
    sys.stdout.write(truncate_changelog(render(prev_tag, commits, highlights), CHANGELOG_MAX_CHARS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
