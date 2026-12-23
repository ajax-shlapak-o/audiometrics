#!/usr/bin/env python3
"""Run the Lua tests without a system Lua: pip install lupa"""
import pathlib, sys, os
from lupa import lua54
os.chdir(pathlib.Path(__file__).resolve().parent.parent)
lua = lua54.LuaRuntime(unpack_returned_tuples=True)
lua.execute("NO_EXIT = true")
lua.execute(open("tests/run.lua", encoding="utf-8").read())
sys.exit(1 if lua.eval('require("tests.helpers").failures') else 0)
