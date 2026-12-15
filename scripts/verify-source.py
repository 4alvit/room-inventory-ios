#!/usr/bin/env python3
"""Check source metadata and public release boundaries without invoking Xcode."""
from __future__ import annotations

import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys

import yaml

ROOT = Path(__file__).resolve().parents[1]


def main() -> None:
    version = (ROOT / "VERSION").read_text().strip()
    if not re.fullmatch(r"(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)", version):
        raise SystemExit("VERSION must be a numeric X.Y.Z base version")
    project = yaml.safe_load((ROOT / "project.yml").read_text())
    settings = project["settings"]["base"]
    if settings["MARKETING_VERSION"] != "0.0.0" or str(settings["CURRENT_PROJECT_VERSION"]) != "1":
        raise SystemExit("project.yml must carry the version placeholders, not a release")
    policy = json.loads((ROOT / ".release-policy.json").read_text())
    if (policy.get("version_state") or {}).get("file") != "VERSION":
        raise SystemExit("VERSION must be the one authored version file")
    declared = {(item["path"], item.get("field")) for item in policy["versioning"]["files"]}
    if declared != {
        ("project.yml", "settings.base.MARKETING_VERSION"),
        ("project.yml", "settings.base.CURRENT_PROJECT_VERSION"),
    }:
        raise SystemExit("The version inputs must be the two project.yml settings")
    for path in ROOT.joinpath("App").rglob("Info.plist"):
        with path.open("rb") as stream:
            if "$(MARKETING_VERSION)" not in stream.read().decode():
                raise SystemExit(f"Info.plist must reference MARKETING_VERSION: {path.name}")
    if policy["repository"] != "4alvit/room-inventory-ios" or policy["version_file"] != "VERSION":
        raise SystemExit("Unexpected release repository or version source")
    for path in ROOT.joinpath("App").rglob("*.plist"):
        with path.open("rb") as stream:
            plistlib.load(stream)
    for path in ROOT.joinpath("App").rglob("*.xcprivacy"):
        with path.open("rb") as stream:
            plistlib.load(stream)
    store = json.loads((ROOT / "App/RoomInventory.storekit").read_text())
    if not any(product.get("type") == "NonConsumable" for product in store["products"]):
        raise SystemExit("StoreKit fixture must contain a non-consumable product")
    plans = project["schemes"]["RoomInventory"]["test"].get("testPlans", [])
    if not any(plan.get("path") == "RoomInventory.xctestplan" and plan.get("defaultPlan") for plan in plans):
        raise SystemExit("Hosted tests require the checked-in test plan")
    plan = json.loads((ROOT / "RoomInventory.xctestplan").read_text())
    if {target["target"]["name"] for target in plan["testTargets"]} != {"RoomInventoryTests", "RoomInventoryUITests"}:
        raise SystemExit("The test plan must include both hosted unit and UI tests")
    tracked = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().split("\0")
    forbidden = (".p12", ".p8", ".mobileprovision", ".tfstate", ".roominventory", ".ipa")
    for name in tracked:
        if name.endswith(forbidden) or any(part in {"DerivedData", "release-dist", "xcuserdata"} for part in Path(name).parts):
            raise SystemExit(f"Private/generated file must not be tracked: {name}")
    subprocess.run([sys.executable, str(ROOT / "scripts/verify-localizations.py"), "--root", str(ROOT)], check=True)
    print("Source metadata and tracked-file boundaries passed")


if __name__ == "__main__":
    main()
