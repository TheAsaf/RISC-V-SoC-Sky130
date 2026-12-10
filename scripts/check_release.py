"""Verify same-commit physical and coverage evidence before tagging a release."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import unquote
from xml.etree import ElementTree

from collect_coverage import REQUIREMENTS
from preflight import ROOT, required_file, sha256


REQUIRED_CHECKS = {
    "router_drc", "streamout", "gds_supply_isolation", "deck_drc", "lvs", "antenna",
    "timing_tt_nominal", "constraint_coverage", "cdc", "postroute_gls_1ps",
    "postroute_gls_zero_delay",
}


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def check_physical(build, commit):
    report = json.loads(required_file(build / "signoff.json").read_text())
    checks = report["checks"]
    missing = REQUIRED_CHECKS - checks.keys()
    failed = [f"{name}: {result.get('failure', result['status'])}"
              for name, result in checks.items() if result["status"] != "pass"]
    if missing or failed or report["qualified"] is not True:
        raise ValueError(f"physical signoff failed in {build}: missing {sorted(missing)}, {failed}")
    config = json.loads(required_file(build / "configuration.json").read_text())
    if report["git_commit"] != commit or config["git_commit"] != commit or report["implementation"] != config:
        raise ValueError(f"implementation and signoff must match release commit {commit}")
    if sha256(required_file(build / "routed.gds")) != checks["streamout"]["evidence"]:
        raise ValueError("streamed GDS hash differs from the signoff report")
    for check in ("postroute_gls_1ps", "postroute_gls_zero_delay"):
        trace = required_file(build / checks[check]["evidence"])
        log = required_file(trace.with_name("simulate.log"))
        if not re.search(r"(?m)^PASS signature UVPCR,", log.read_text()):
            raise ValueError(f"missing passing GLS result in {log}")


def check_coverage(path, commit):
    report = json.loads(required_file(path).read_text())
    if report["git_commit"] != commit or report["seeds"] != list(range(1, 65)):
        raise ValueError(f"coverage must use seeds 1–64 on release commit {commit}")
    for group, bins in REQUIREMENTS.items():
        measured = report["coverage"][group]
        if measured != {"hit": len(bins), "required": len(bins), "missing": [], "unexpected": []}:
            raise ValueError(f"incomplete {group} functional coverage in {path}")
    junit = ElementTree.parse(required_file(path.with_name("junit.xml"))).getroot()
    if junit.get("failures") != "0" or int(junit.get("tests", "0")) < len(report["seeds"]):
        raise ValueError(f"seeded regression did not pass in {path.parent}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path)
    parser.add_argument("coverage_report", type=Path)
    args = parser.parse_args()
    try:
        if git("status", "--porcelain"):
            raise ValueError("release-check requires a clean checkout")
        commit = git("rev-parse", "HEAD")
        check_physical(args.build, commit)
        check_coverage(args.coverage_report, commit)
        generated = git("ls-files", "--", "build/", "openlane/soc/runs/", "*.odb", "*.spef", "*.gds")
        if generated:
            raise ValueError(f"generated implementation data tracked in Git: {generated}")
        for path in re.findall(r"\]\(([^()\s]+)\)", (ROOT / "README.md").read_text()):
            if not path.startswith(("https://", "http://", "#")):
                target = ROOT / unquote(path.split("#", 1)[0])
                if not target.exists():
                    raise ValueError(f"README evidence path missing: {path}")
    except (KeyError, OSError, ValueError, ElementTree.ParseError, subprocess.CalledProcessError) as exc:
        print(f"FAIL release evidence: {exc}", file=sys.stderr)
        return 1
    print(f"PASS same-commit physical, GLS and full seeded coverage evidence for {commit}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
