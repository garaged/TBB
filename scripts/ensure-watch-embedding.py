#!/usr/bin/env python3
"""Correct XcodeGen's legacy watch embed destination for modern watch apps."""
from pathlib import Path
import re
import sys

path = Path("TBB.xcodeproj/project.pbxproj")
text = path.read_text()
pattern = re.compile(r"(\w+ /\* Embed Watch Content \*/ = \{)(.*?)(\n\s*\};)", re.S)
matches = list(pattern.finditer(text))
if len(matches) != 1:
    sys.exit("Expected exactly one Embed Watch Content build phase")
match = matches[0]
body = match.group(2)
if re.search(r"dstSubfolderSpec = 16;", body):
    body, paths = re.subn(r'dstPath = "?\$\(CONTENTS_FOLDER_PATH\)/Watch"?;', 'dstPath = "";', body)
    body, destinations = re.subn(r"dstSubfolderSpec = 16;", "dstSubfolderSpec = 13;", body)
    if paths != 1 or destinations != 1:
        sys.exit("Unexpected legacy Watch embed build phase")
elif not re.search(r"dstSubfolderSpec = 13;", body):
    sys.exit("Unexpected Watch embed destination")
text = text[:match.start(2)] + body + text[match.end(2):]
path.write_text(text)
