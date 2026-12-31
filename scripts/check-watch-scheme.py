#!/usr/bin/env python3
"""Verify the generated Watch scheme can launch the Watch app."""
from pathlib import Path
from xml.etree import ElementTree

scheme = Path("TBB.xcodeproj/xcshareddata/xcschemes/TBBWatch.xcscheme")
root = ElementTree.parse(scheme).getroot()
reference = root.find("./LaunchAction//BuildableReference")
if reference is None:
    raise SystemExit("TBBWatch scheme has no runnable buildable")
if reference.get("BlueprintName") != "TBBWatch" or reference.get("BuildableName") != "TBBWatch.app":
    raise SystemExit("TBBWatch scheme does not launch TBBWatch.app")
print("Watch scheme launches TBBWatch.app.")
