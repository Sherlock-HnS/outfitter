#!/usr/bin/env python3
"""Roda os testes de tests/*_test.lua sem o GMod, usando LuaJIT (pip install lupa).

Cada teste recebe FILES (o código-fonte do addon como funções já compiladas) e FILES_TEXT (o texto
de cada arquivo); o lua do teste não tem io nem loadstring. Uso: python3 tests/run.py [arquivo_test.lua ...]
"""
import glob
import os
import sys

from lupa import luajit21 as lj

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main(argv):
    tests = argv or sorted(glob.glob(os.path.join(ROOT, "tests", "*_test.lua")))
    failed = 0
    for path in tests:
        lua = lj.LuaRuntime(unpack_returned_tuples=True)
        files = lua.table()
        texts = lua.table()
        loader = lua.eval(
            "function(src, name, files, key) local f, err = loadstring(src, name) "
            "if not f then error(err) end files[key] = f end"
        )
        for src_path in glob.glob(os.path.join(ROOT, "lua", "**", "*.lua"), recursive=True):
            key = os.path.relpath(src_path, ROOT).replace(os.sep, "/")
            with open(src_path, encoding="utf-8", errors="replace") as fh:
                text = fh.read()
            texts[key] = text
            try:
                loader(text, "@" + key, files, key)
            except lj.LuaError:
                continue  # sintaxe só do GMod (continue, !): o teste não carrega esse arquivo
        lua.globals().FILES = files
        lua.globals().FILES_TEXT = texts
        run = lua.eval(
            "function(src, name) local f, err = loadstring(src, name) if not f then return tostring(err) end "
            "local ok, e = pcall(f) if ok then return '' end return tostring(e) end"
        )
        with open(path, encoding="utf-8") as fh:
            err = run(fh.read(), "@" + os.path.relpath(path, ROOT))
        name = os.path.basename(path)
        if err == "" or err.startswith("OK"):
            print(f"ok    {name}")
        else:
            failed += 1
            print(f"FAIL  {name}: {err}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
