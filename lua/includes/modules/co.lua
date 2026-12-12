--setfenv(1,_G)
local NATIVE = MENU_DLL == nil and SERVER == nil and CLIENT == nil

if SERVER then AddCSLuaFile() end

local coroutine = coroutine or require 'coroutine'

local meta = {}
local co = setmetatable({}, meta)
local s, look = {}, {}
co.stack = s

-- ============================================================
-- current_ply is now per-coroutine instead of a global.
-- Prevents race conditions when multiple players are fetching
-- outfits simultaneously (one coroutine's ply used to overwrite
-- the others, causing ShouldStripLuaFromDownloads to get a nil ply).
--
-- FIX: coroutine.running() returns nil OUTSIDE a coroutine (main
-- thread). Assigning a table with nil key crashes with "table index
-- is nil". We use a sentinel key for the main thread case.
-- ============================================================
local ply_by_thread = setmetatable({}, { __mode = "k" })
local MAIN_THREAD_KEY = "outfitter_main_thread_sentinel"

function co.set_current_ply(ply)
    local thread = coroutine.running()
    if thread then
        ply_by_thread[thread] = ply
    else
        ply_by_thread[MAIN_THREAD_KEY] = ply
    end
end

function co.get_current_ply()
    local thread = coroutine.running()
    if thread then
        return ply_by_thread[thread]
    end
    return ply_by_thread[MAIN_THREAD_KEY]
end

local function push(thread)
    local n = #s + 1
    s[n] = thread
    look[thread] = n
    return n
end

local function pop()
    local n = #s
    local thread = s[n]
    look[thread] = nil
    s[n] = nil
    return thread, n
end

local function peek()
    local n = #s
    return s[n], n
end

local function has(thread)
    return look[thread]
end

if not NATIVE then
    _G.co = co
end

co._SimpleTimer   = not NATIVE and timer.Simple or function() error "Please implement co._SimpleTimer" end

local waitticks   = {}
local
SLEEP,
CO_RET,
SLEEP_TICK,
CO_END,
CALLBACK,
CALL_OUTSIDE,
CALL_OUTSIDE_NORET,
ENDED,
ABORTED,
RETURN_RESULT,
_
                  = {}, {}, {}, {}, {}, {}, {}, {}, {}, {}

local extra_state = setmetatable({}, { __mode = 'k' })

local function check_coroutine(thread)
    if thread == nil then
        thread = coroutine.running()
    end
    local curco = peek()
    if curco ~= thread then
        error("Not inside co-style coroutine", 2)
    end
    if not thread then
        error("Can not call outside coroutine", 2)
    end
end

local function in_co(thread)
    if thread == nil then
        thread = coroutine.running()
    end
    local curco = peek()
    return curco == thread and thread
end

co.running = in_co

local function __re(thread, ok, t, val, ...)
    pop()

    if not ok then
        ErrorNoHalt("[CO] " .. debug.traceback(thread, tostring(t)) .. '\n')
        return
    end

    if t == SLEEP then
        co._SimpleTimer(val, function()
            co._re(thread, SLEEP)
        end)

        return
    elseif t == SLEEP_TICK then
        table.insert(waitticks, thread)
    elseif t == CALLBACK or t == nil then
    elseif t == CALL_OUTSIDE then
        co._re(thread, CALL_OUTSIDE, val(...))
    elseif t == CALL_OUTSIDE_NORET then
        co._re(thread, CALL_OUTSIDE_NORET)
        val(...)
    elseif t == CO_END then
        local t = extra_state[thread]
        if t ~= nil and t ~= ENDED and t ~= ABORTED then
            for _, thread2 in next, t do
                co._re(thread2, true, val, ...)
            end
        end
        extra_state[thread] = ENDED
        return val, ...
    elseif t == CO_RET then
        co._re(thread, CO_RET)
        return val, ...
    else
        ErrorNoHalt("[CO] Unhandled " .. tostring(t) .. '\n')
    end
end

co._re = function(thread, ...)
    if extra_state[thread] == ABORTED then return end

    local status = coroutine.status(thread)
    if status == "running" then
    elseif status == "dead" then
        assert(false, "Cannot resume a dead co thread.\nContact your systems necromancer!")
        return
    elseif status == "suspended" then
    else
        assert(false, "Unknown coroutine status!?")
    end

    push(thread)

    return __re(thread, coroutine.resume(thread, ...))
end

function co.alive(thread)
    if extra_state[thread] == ABORTED then return false, 'aborted' end
    if extra_state[thread] == ENDED then return false, 'ended' end

    local status = coroutine.status(thread)
    if status == "running" then
        return true, "running"
    elseif status == "dead" then
        return false, 'dead'
    elseif status == "suspended" then
        return true, 'suspended'
    end

    assert(false, "Unknown coroutine status!?")
end

function co.finish(...)
    coroutine.yield(CO_END, ...)
    assert(false, "co.finish() returned")
end

function co.kill(thread)
    local status = coroutine.status(thread)

    local t = extra_state[thread]
    extra_state[thread] = ABORTED
    if t ~= nil and t ~= ENDED and t ~= ABORTED then
        for _, thread2 in next, t do
            co._re(thread2, false, 'killed')
        end
    end
end

local function Think()
    local count = #waitticks
    for i = count, 1, -1 do
        local thread = table.remove(waitticks, i)
        co._re(thread, SLEEP_TICK)
    end
end
co._Think = Think

if not NATIVE then
    hook.Add(MENU_DLL and "Think" or "Tick", "colib", co._Think)
end

function meta:__call(func, ...)
    assert(type(func) == 'function', "invalid parameter supplied")

    local thread = coroutine.create(function(...)
        func(...)
        return CO_END
    end)

    return thread, co._re(thread, ...)
end

function co.wrap(func, ...)
    assert(type(func) == 'function', "invalid parameter supplied")

    local thread = coroutine.create(function(...)
        func(...)
        return CO_END
    end)

    return function(...)
        return co._re(thread, ...)
    end
end

function co.join(thread2)
    local thread = co.running()
    if extra_state[thread2] == ENDED then
        return nil, 'ended'
    end
    if extra_state[thread2] == ABORTED then
        return nil, 'aborted'
    end
    local t = extra_state[thread2]
    if not t then
        t = {}
        extra_state[thread2] = t
    end

    t[#t + 1] = thread
    return true, coroutine.yield(nil)
end

function co.make(...)
    local thread = in_co()
    if thread then return false, thread end

    local func = debug.getinfo(2).func
    return true, co(func, ...)
end

local function wrap(ok, a, ...)
    if ok then
        return ...
    end
end

function co.wait(delay)
    check_coroutine()
    local ret = coroutine.yield(SLEEP, tonumber(delay) or 0)
    if ret ~= SLEEP then
        error("Invalid return value from yield: " .. tostring(ret))
    end
end

function co.waittick()
    check_coroutine()

    local ret = coroutine.yield(SLEEP_TICK)
    if ret ~= SLEEP_TICK then
        error("Invalid return value from yield: " .. tostring(ret))
    end
end

co.sleep = co.wait

local function wrap(ret, ...)
    if ret ~= CALL_OUTSIDE then
        error("Invalid return value from yield: " .. tostring(ret))
    end

    return ...
end

function co.extern(func, ...)
    check_coroutine()

    return wrap(coroutine.yield(CALL_OUTSIDE, func, ...))
end

function co.expcall(...)
    return co.extern(xpcall, ...)
end

local function wrap(ret, ...)
    if ret ~= CALL_OUTSIDE_NORET then
        error("Invalid return value from yield: " .. tostring(ret))
    end

    assert(not (...), "noreturn returned?")

    return ...
end

function co.extern_noret(func, ...)
    check_coroutine()

    return wrap(coroutine.yield(CALL_OUTSIDE_NORET, func, ...))
end

function co.expcall_noret(...)
    return co.extern_noret(xpcall, ...)
end

function co.newcb2(res)
    local thread = peek()

    check_coroutine(thread)


    local called, _1, _2, _3, _4, _5, _6, _7
    local CB
    CB = function(a, ...)
        if a == RETURN_RESULT then
            return called, _1, _2, _3, _4, _5, _6, _7
        end

        if in_co(thread) then
            called, _1, _2, _3, _4, _5, _6, _7 = true, ...
            return res
        end

        return co._re(thread, CALLBACK, CB, a, ...)
    end
    return CB
end

function co.newcb()
    local thread = peek()

    check_coroutine(thread)

    local CB
    CB = function(...)
        return co._re(thread, CALLBACK, CB, ...)
    end
    return CB
end

function co.extern_waitcb(func)
    local cb = co.newcb()
    co.extern_noret(func, cb)
    return co.waitcb(cb)
end

function co.extern_waitone(func, ...)
    co.extern_noret(func, ...)
    return co.waitone()
end

function co.ret(...)
    local ret = coroutine.yield(CO_RET, ...)
    if ret ~= CO_RET then
        error("Invalid return value from yield: " .. tostring(ret))
    end
end

function co.yield(...)
    co.yield_prepare()
    coroutine.yield(...)
end

function co.yielder_begin(...)
    co.yield_prepare()
    while coroutine.yield(...) ~= CALLBACK do end
end

function co.yielder_finish(thread)
    return co._re(thread, CALLBACK)
end

function co.yield_prepare()
    coroutine.yield(CALLBACK)
end

local function _waitonewrap(caller, ...)
    return ...
end

function co.waitcb(cb)
    if cb == nil then
        return _waitonewrap(co.waitone())
    end

    check_coroutine()

    local function wrap(ret, caller, ...)
        if ret ~= CALLBACK then
            error("Invalid return value from yield: " .. tostring(ret))
        end
        if caller ~= cb then
            error("Wrong callback returned")
        end
        return ...
    end

    return wrap(coroutine.yield(CALLBACK))
end

local function removeone(_, ...) return ... end

function co.waitcb2(cb)
    check_coroutine()

    if (cb(RETURN_RESULT)) then
        return removeone(cb(RETURN_RESULT))
    end

    local function wrap(ret, caller, ...)
        if ret ~= CALLBACK then
            error("Invalid return value from yield: " .. tostring(ret))
        end
        if caller ~= cb then
            error("Wrong callback returned")
        end
        return ...
    end

    return wrap(coroutine.yield(CALLBACK))
end

local function wrap(ret, caller, ...)
    if ret ~= CALLBACK then
        error("Invalid return value from yield: " .. tostring(ret))
    end
    return caller, ...
end

function co.waitone()
    check_coroutine()

    return wrap(coroutine.yield(CALLBACK))
end

local function error_propagator(ok, err, ...)
    if not ok then
        error(err)
    end

    return err, ...
end

function co.worker(worker, ...)
    local queue = {}
    local started
    local task
    local function work()
        while queue[1] do
            task = queue[1]
            table.remove(queue, 1)
            started = false
            task[1](true, worker(unpack(task, 2)))
            started = true
            task = nil
        end
    end

    local function thread()
        started = true

        co.waittick()

        local ok, err
        while not ok do
            ok, err = xpcall(work, debug.traceback)
            if not ok and err then
                if task then
                    task[1](false, err)
                else
                    ErrorNoHalt('[Worker] ' .. err .. '\n')
                end
            end
        end
        started = false
    end
    local function resume()
        if started then return end
        started = true
        co(thread)
    end
    local function add_task(...)
        local cb = co.newcb()
        queue[#queue + 1] = { cb, ... }
        resume()
        return error_propagator(co.waitcb(cb))
    end

    return add_task, queue, ...
end

function co.work_cacher_filter(filter, worker, cache, ...)
    local function check_cache(key, ret1, ...)
        local cached = cache[key]
        if cached then
            local keep = filter(key, ret1, ...)
            if not keep then
                cache[key] = nil
            end
        end
        return ret1, ...
    end
    local function filter_processor(key, ...)
        return check_cache(key, worker(key, ...))
    end
    return filter_processor, cache, ...
end

-- ============================================================
-- FIX: era `local WEAK = { __index='v' }`.
-- `__index='v'` faz herança (busca a chave em t.v), NÃO faz tabela
-- fraca. Tabela fraca em GMod/LuaJIT é `{ __mode='v' }`. Se alguém
-- chamar co.work_cacher(fn, true) como estava, `cache[key]` pra chave
-- undefined estoura "attempt to index nil" (cache.v é nil).
-- O bug era dormente porque os 3 usos no codebase passam weak=nil.
-- ============================================================
local WEAK = { __mode = 'v' }
function co.work_cacher(worker, weak)
    local cache = weak and setmetatable({}, WEAK) or {}

    local function cache_this(key, ...)
        cache[key] = { ... }
        return ...
    end

    local function cacher(key, ...)
        local cached = cache[key]
        if cached then
            return unpack(cached)
        end
        return cache_this(key, worker(key, ...))
    end
    return cacher, cache
end

function co.future(func, ...)
    local cb
    local returned
    local function mediator(...)
        returned = true
        if cb then
            cb(...)
        end

        return ...
    end
    local thread2 = co(function(...)
        co.yield(mediator(func(...)))
        assert(false, "co.future() should not continue")
    end, ...)

    local function future_wait()
        if returned then
            return coroutine.resume(thread2)
        end

        cb = co.newcb()
        return co.waitcb(cb)
    end
    return future_wait
end

return co, co._Think
