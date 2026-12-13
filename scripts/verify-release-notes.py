#!/usr/bin/env python3
"""Check the release workflow's published notes and notes-file wiring."""

from pathlib import Path
import re
import sys
import textwrap


WORKFLOW = Path(__file__).resolve().parents[1] / ".github/workflows/release.yml"
NOTES_PATH = "$RUNNER_TEMP/notes.md"
INTEL_VALIDATION_BOUNDARY = (
    "Intel Mac hardware validation is not performed by this automated release gate."
)


def extract_step(workflow: str, name: str, next_name: str) -> str:
    pattern = re.compile(
        rf"^      - name: {re.escape(name)}\n(?P<step>.*?)(?=^      - name: {re.escape(next_name)}\n)",
        re.MULTILINE | re.DOTALL,
    )
    match = pattern.search(workflow)
    if match is None:
        raise ValueError(f"missing workflow step: {name}")
    return match.group("step")


def extract_heredoc(step: str, label: str) -> tuple[str, str]:
    start_pattern = re.compile(
        r"^[ \t]*cat[ \t]+>[ \t]+(?P<path>['\"][^'\"]+['\"]|[^ \t]+)"
        r"[ \t]+<<['\"](?P<delimiter>[A-Za-z_][A-Za-z0-9_]*)['\"][ \t]*$",
        re.MULTILINE,
    )
    start = start_pattern.search(step)
    if start is None:
        raise ValueError(f"{label} step does not write notes with a heredoc")

    end_pattern = re.compile(
        rf"^[ \t]*{re.escape(start.group('delimiter'))}[ \t]*$",
        re.MULTILINE,
    )
    end = end_pattern.search(step, start.end())
    if end is None:
        raise ValueError(f"{label} notes heredoc is not terminated")

    path = start.group("path").strip("'\"")
    body = textwrap.dedent(step[start.end() : end.start()]).strip()
    if path != NOTES_PATH:
        raise ValueError(f"{label} notes use {path!r}, expected {NOTES_PATH!r}")
    if not body:
        raise ValueError(f"{label} notes heredoc is empty")
    return path, body


def check_template(label: str, step: str, signing_status: str) -> tuple[list[str], str | None]:
    errors = []
    try:
        path, notes = extract_heredoc(step, label)
    except ValueError as error:
        return [str(error)], None

    required = (
        "macOS 13 or later is required.",
        "Universal binary: arm64 + x86_64.",
        INTEL_VALIDATION_BOUNDARY,
        signing_status,
    )
    for text in required:
        if text not in notes:
            errors.append(f"{label} notes are missing {text!r}")
    return errors, path


def check_publish_notes_file(step: str, expected_path: str) -> list[str]:
    matches = re.findall(
        r"--notes-file[ \t]+(?P<path>['\"]?[^ \t'\"]+['\"]?)",
        step,
    )
    if not matches:
        return ["Publish GitHub Release step does not use --notes-file"]

    paths = [path.strip("'\"") for path in matches]
    invalid_paths = [path for path in paths if path != expected_path]
    if invalid_paths:
        return [
            "Publish GitHub Release step uses "
            f"{invalid_paths!r} for --notes-file, expected {expected_path!r}"
        ]
    return []


def main() -> int:
    workflow = WORKFLOW.read_text()
    try:
        developer_id = extract_step(
            workflow, "Package and notarize with Developer ID", "Package with ad-hoc signing"
        )
        ad_hoc = extract_step(workflow, "Package with ad-hoc signing", "Publish GitHub Release")
        publish = extract_step(workflow, "Publish GitHub Release", "Remove temporary signing material")
    except ValueError as error:
        print(f"release notes check failed: {error}", file=sys.stderr)
        return 1

    errors = []
    developer_errors, developer_path = check_template(
        "Developer ID", developer_id, "Developer ID signed and notarized"
    )
    ad_hoc_errors, ad_hoc_path = check_template("ad-hoc", ad_hoc, "ad-hoc signed")
    errors.extend(developer_errors)
    errors.extend(ad_hoc_errors)

    if developer_path != ad_hoc_path:
        errors.append(
            "Developer ID and ad-hoc notes use different paths "
            f"({developer_path!r} and {ad_hoc_path!r})"
        )
    if developer_path is not None:
        errors.extend(check_publish_notes_file(publish, developer_path))

    if errors:
        for error in errors:
            print(f"release notes check failed: {error}", file=sys.stderr)
        return 1
    print(
        "release notes check passed: both heredoc templates state macOS 13+, arm64 + x86_64, "
        "the Intel hardware validation boundary, signing status, and shared publish path"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
