-- Cache LRU (MakeLRU em cl_util.lua). FILES_TEXT é preenchido pelo runner.
local checks = 0
local function check(value, what)
    checks = checks + 1
    if not value then error("FALHOU: " .. what, 2) end
end

local text = FILES_TEXT["lua/outfitter/cl_util.lua"]
local from = text:find("local function MakeLRU", 1, true)
local to = text:find("_M.MakeLRU", 1, true)
check(from and to and to > from, "MakeLRU existe em cl_util.lua")
local chunk = assert(loadstring(text:sub(from, to - 1) .. "\nreturn MakeLRU"))
local MakeLRU = chunk()

local lru = MakeLRU(3)
lru.set("a", 1) lru.set("b", 2) lru.set("c", 3)
check(lru.get("a") == 1, "a ainda está lá (e vira o mais recente)")
lru.set("d", 4)
check(not lru.has("b"), "b era o menos recente e saiu")
check(lru.has("a") and lru.has("c") and lru.has("d"), "os outros ficam")
lru.set("a", 10)
check(lru.get("a") == 10, "set sobrescreve sem crescer")
lru.set("e", 5)
check(not lru.has("c"), "c saiu depois de a ser tocado")
lru.remove("e")
lru.set("f", 6) lru.set("g", 7)
local count = 0
for _, k in ipairs { "a", "c", "d", "e", "f", "g" } do if lru.has(k) then count = count + 1 end end
check(count == 3, "nunca passa do teto de 3")
lru.set("a", nil)
check(not lru.has("a"), "set com nil remove")
error("OK " .. checks .. " verificacoes", 0)
