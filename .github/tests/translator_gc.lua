-- Run from the repo root: lua .github/tests/translator_gc.lua [translator_path]
-- GC policy regression at the Lua translator entry points. Rime bindings are fixtures.
package.path = "lua/?.lua;" .. package.path
local translator = assert(loadfile(arg[1] or "lua/mylua/pseudo_moran.lua"))()
local mode = arg[2]
local limit = 6
local methods = {get_string = function() end, get_bool = function() end}
function methods:get_int(key)
    if key == "moran/gc_step_interval" then return self.interval end
    if key == "moran/max_candidates" then return limit end
end

Component = {Translator = function(_, _, ticket)
    return {query = function(_, input)
        if input == "x" or ticket ~= "script_translator@frequency" then return nil end
        return {iter = function()
            local i = 0
            return function()
                i = i + 1
                if i <= limit + 2 then
                    return {text = "字" .. i, type = "phrase", comment = "", preedit = input}
                end
            end
        end}
    end}
end}
yield = coroutine.yield
local calls = {}
local collect = collectgarbage
collectgarbage = function(op, ...)
    calls[#calls + 1] = op or "collect"
    return collect(op, ...)
end

local function run(interval)
    local env = {engine = {context = {input = ""}, schema = {config = setmetatable(
        {interval = interval}, {__index = methods})}}}
    calls = {}
    translator.init(env)
    local function query(input, first_only)
        env.engine.context.input = input
        local co = coroutine.create(function() translator.func(input, {}, env) end)
        local out = {}
        while coroutine.status(co) ~= "dead" do
            local ok, cand = coroutine.resume(co)
            assert(ok, cand)
            if cand then
                out[#out + 1] = table.concat({cand.text, cand.type, cand.comment, cand.preedit}, "/")
                if first_only then break end
            end
        end
        return table.concat(out, "|")
    end
    local expected = {}
    for i = 1, limit do expected[i] = "字"..i.."/phrase//ab" end
    for query_index,input in ipairs({"ab","ab","x","ab","x","ab","ab","ab"}) do
        local first_only = input == "ab" and query_index % 2 == 0 and query_index ~= 8
        local got = query(input, first_only)
        assert(got == (input == "x" and "" or first_only and expected[1] or table.concat(expected,"|")),got)
    end
    translator.fini(env)
    if mode ~= "baseline" then
        local n = interval and interval > 0 and math.floor(8 / interval) or 0
        assert(#calls == n, ("interval=%s: expected %s GC calls, saw %s"):format(tostring(interval), n, #calls))
        for _,op in ipairs(calls) do assert(op == "step",op) end
    end
end
run(nil); run(0); run(-1); run(1); run(3); run(8)
if mode ~= "baseline" then
    calls = {}
    local resources = {translator = {}, charset = {}, memo = {}, shortest_codes = {}}
    require("moran.moran_english").translator.fini(resources)
    require("moran.moran_charset_filter").fini(resources)
    require("moran.moran_hint_filter").fini(resources)
    assert(not (resources.translator or resources.charset or resources.memo or resources.shortest_codes) and #calls == 0, "teardown must release references without forcing GC")
end
collectgarbage = collect
print("ok: default/off/legacy cadence, candidate stream, early disposal, empty results and teardown")
