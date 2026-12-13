#!/usr/bin/env python3
"""Check the release workflow's published notes for required compatibility details."""

from pathlib import Path
import re
import sys


WORKFLOW = Path(__file__).resolve().parents[1] / ".github/workflows/release.yml"


def extract_step(workflow: str, name: str, next_name: str) -> str:
    pattern = re.compile(
        rf"^      - name: {re.escape(name)}\n(?P<step>.*?)(?=^      - name: {re.escape(next_name)}\n)",
        re.MULTILINE | re.DOTALL,
    )
    match = pattern.search(workflow)
    if match is None:
        raise ValueError(f"missing workflow step: {name}")
    return match.group("step")


def check_template(label: str, step: str, signing_status: str) -> list[str]:
    errors = []
    if "notes.md" not in step:
        errors.append(f"{label} step does not write notes.md")
    for required in ("macOS 13 or later", "Universal binary: arm64 + x86_64", signing_status):
        if required not in step:
            errors.append(f"{label} notes are missing {required!r}")
    return errors


def main() -> int:
    workflow = WORKFLOW.read_text()
    try:
        developer_id = extract_step(
            workflow, "Package and notarize with Developer ID", "Package with ad-hoc signing"
        )
        ad_hoc = extract_step(workflow, "Package with ad-hoc signing", "Publish GitHub Release")
    except ValueError as error:
        print(f"release notes check failed: {error}", file=sys.stderr)
        return 1

    errors = check_template("Developer ID", developer_id, "Developer ID signed and notarized")
    errors.extend(check_template("ad-hoc", ad_hoc, "ad-hoc signed"))
    if errors:
        for error in errors:
            print(f"release notes check failed: {error}", file=sys.stderr)
        return 1
    print("release notes check passed: both templates state macOS 13+, arm64 + x86_64, and signing status")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
