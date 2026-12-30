"""Mede o custo da coleta de lixo na cópia do addon (gma.build), sem disco: só o Lua.

Uso: python3 tests/bench_gc.py. Os números são desta máquina, servem para comparar os intervalos.
"""
import os

from lupa import luajit21 as lj

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
with open(os.path.join(ROOT, "lua", "outfitter", "gma.lua"), encoding="utf-8") as fh:
    src = fh.read()
lua=lj.LuaRuntime()
lua.execute(r'''
function module() end
package.seeall=nil
SERVER=false CLIENT=true
util={CRC=function(d) return 0 end,JSONToTable=function() return {} end,TableToJSON=function() return "{}" end}
file={CreateDir=function() end}
string.GetExtensionFromFilename=function(p) return p:match("%.([^%.]+)$") or "" end
function istable(x) return type(x)=="table" end
_M=_G
local blob=string.rep("x",1024*1024)
-- arquivo em memória: N arquivos de 1 MB
function fakein()
  return {Read=function(_,n) return blob:sub(1,n-1)..string.char(math.random(65,90)) end,Seek=function() end,Tell=function() return 0 end,EndOfFile=function() return true end}
end
function fakeout() return {Write=function() end,WriteULong=function() end,WriteLong=function() end,Tell=function() return 1 end} end
''')
lua.execute(src)
lua.execute(r'''
-- heap parecido com o de um client: ~150 MB de tabelas
heap={} for i=1,1500000 do heap[i]={i} end
collectgarbage()
function run(mb,every,step)
  local files={} for i=1,mb do files[i]={filename="a"..i..".vtf",size=1024*1024,ext="vtf",offset=0} end
  local meta={gma_version=3,steamid={0,0},timestamp={0,0},addon_version=1,files=files,fd=fakein()}
  local accu=0
  collectgarbage()
  local t=os.clock()
  if step then collectgarbage('step',40000) end
  build(meta,fakeout(),function(sz)
    if not step then return end
    if sz==true or sz==false then collectgarbage('step',40000) end
    accu=accu+(tonumber(sz) or 0)
    if accu>=every then accu=0 collectgarbage('step',step) end
  end)
  return (os.clock()-t)*1000, collectgarbage'count'/1024
end
''')
g = lua.globals()
for mb in (30, 100):
    for name, every in (("a cada 1 MB", 1), ("a cada 16 MB", 16), ("a cada 32 MB", 32)):
        ms, _ = g.run(mb, every * 1024 * 1024, 20000)
        print(f"{mb} MB, coleta {name}: {ms:.0f} ms")
