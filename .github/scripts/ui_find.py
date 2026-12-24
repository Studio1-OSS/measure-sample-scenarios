"""Prints the centre of the first on-screen element whose text or description
matches. Reads a UI Automator dump on stdin.

    adb exec-out uiautomator dump /dev/tty | python3 ui_find.py "Go online"
"""
import re
import sys
import xml.etree.ElementTree as ET

wanted = sys.argv[1]
raw = sys.stdin.read()
start = raw.find("<?xml")
if start < 0:
    sys.exit(1)
end = raw.rfind("</hierarchy>")
try:
    root = ET.fromstring(raw[start:end + len("</hierarchy>")])
except ET.ParseError:
    sys.exit(1)

def matches(node, exact):
    for attr in ("text", "content-desc"):
        value = node.get(attr) or ""
        if (value == wanted) if exact else (wanted in value):
            return True
    return False

for exact in (True, False):
    for node in root.iter("node"):
        if matches(node, exact):
            m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", node.get("bounds", ""))
            if m:
                x1, y1, x2, y2 = map(int, m.groups())
                print((x1 + x2) // 2, (y1 + y2) // 2)
                sys.exit(0)
sys.exit(1)
