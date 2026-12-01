"""Runs the addon offline in plain Lua 5.1 against a stubbed WoW API.

Usage (from the addon folder, which is also the repository root):
    pip install lupa
    python Tests/run_harness.py                 # runs everything, exit code 1 on failures
    python Tests/run_harness.py --log out.txt   # also writes the addon log produced during the run
"""
import os
import sys

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    sys.exit("lupa is missing: pip install lupa")

here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(here)  # the addon folder (ArcaneConcierge.toc) is one level up
log_out = None
if "--log" in sys.argv:
    log_out = sys.argv[sys.argv.index("--log") + 1]

lua = LuaRuntime(unpack_returned_tuples=True)
lua.globals().ROOT = root
with open(os.path.join(here, "harness.lua"), encoding="utf-8") as f:
    src = f.read()
try:
    result = lua.execute(src)
except Exception as e:  # noqa: BLE001
    print("HARNESS CRASH:", e)
    sys.exit(2)

fails = [result["fails"][i] for i in range(1, len(result["fails"]) + 1)]
print("passed:", result["passes"], "failed:", len(fails))
for line in fails:
    print("  FAIL:", line)
if log_out:
    with open(log_out, "w", encoding="utf-8") as f:
        f.write(lua.globals().LOG_DUMP)
sys.exit(1 if fails else 0)
