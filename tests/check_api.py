#!/usr/bin/env python3
"""Every ImGui.* name used by the script must exist in the ReaImGui sources.

usage: git clone https://github.com/cfillion/reaimgui && python3 tests/check_api.py reaimgui
"""
import pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
sources = "\n".join(p.read_text(errors="ignore") for p in pathlib.Path(sys.argv[1], "api").glob("*.[ch]pp"))
functions = set(re.findall(r"API_(?:EEL_)?FUNC\([0-9_]+,\s*[^,]+,\s*(\w+)", sources))
enums = set(re.findall(r"API_ENUM\([0-9_]+,\s*(\w+)", sources))
used = set()
for f in [root / "AudioMetrics.lua", root / "lib" / "ui.lua", root / "lib" / "theme.lua"]:
    used |= set(re.findall(r"\bImGui\.([A-Z]\w+)", f.read_text()))
theme = (root / "lib" / "theme.lua").read_text()
table = theme[theme.index("Theme.colors = {"):].split("\n}", 1)[0]
used |= {"Col_" + name for name in re.findall(r"(\w+) = ", table.split("{", 1)[1])}
known = functions | enums
missing = sorted(used - known)
print(f"{len(used)} names used, {len(functions)} functions and {len(enums)} enums known")
print("missing:", missing if missing else "none")
sys.exit(1 if missing else 0)
