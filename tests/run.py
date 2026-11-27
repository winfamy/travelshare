"""Run the Lua specs with a real Lua 5.1 VM (same version as the WoW client).

    pip install lupa
    python tests/run.py
"""
import os
import sys

import lupa.lua51 as lupa

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(root)

failed = False
for name in sorted(os.listdir("tests")):
    if name.endswith("_spec.lua"):
        print(f"== {name}")
        lua = lupa.LuaRuntime()
        # Lua's os.exit would kill the Python process without flushing; capture it instead.
        lua.execute("os.exit = function(code) error('__exit__:' .. tostring(code or 0)) end")
        try:
            lua.execute(f'dofile("tests/{name}")')
        except lupa.LuaError as e:
            if "__exit__:0" not in str(e):
                failed = True
                if "__exit__" not in str(e):
                    print(e)

sys.exit(1 if failed else 0)
