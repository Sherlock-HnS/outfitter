#!/usr/bin/env python3
"""Confere se todo arquivo .lua do addon compila no LuaJIT (pip install lupa).

O GMod aceita `continue`, `!` e `&&`, o LuaJIT puro não: este repositório usa só a sintaxe padrão,
então qualquer erro aqui também seria erro no jogo.
"""
import glob
import os
import sys

from lupa import luajit21 as lj

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    lua = lj.LuaRuntime()
    compile_ = lua.eval(
        "function(src, name) local f, err = loadstring(src, name) if f then return '' end return tostring(err) end"
    )
    bad = 0
    total = 0
    for path in sorted(glob.glob(os.path.join(ROOT, "**", "*.lua"), recursive=True)):
        if "/.git/" in path:
            continue
        total += 1
        with open(path, encoding="utf-8", errors="replace") as fh:
            err = compile_(fh.read(), "@" + os.path.relpath(path, ROOT))
        if err:
            bad += 1
            print("ERRO", err)
    print(f"{total} arquivos, {bad} com erro de sintaxe")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
