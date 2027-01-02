-- Run from the repo root: lua5.4 .github/tests/pseudo_moran.lua
-- Unit tests for pseudo_moran.lua single-translator default, opt-in model candidate,
-- bounded sentence/completion buffering, fixed injection, and ijrq deferral.
package.path = "lua/?.lua;" .. package.path
local translator = assert(loadfile("lua/mylua/pseudo_moran.lua"))()

yield = coroutine.yield

local function make_cand(text, ctype, preedit, comment)
    local c = {
        text = text,
        type = ctype or "phrase",
        preedit = preedit or "",
        comment = comment or "",
    }
    function c:get_genuine() return self end
    return c
end

local function make_iter_translation(list)
    return {
        iter = function()
            local i = 0
            return function()
                i = i + 1
                return list[i]
            end
        end,
    }
end

local function run_case(opts)
    local instantiated = {}
    local queried = {}
    local smart_pulls = 0

    Component = {
        Translator = function(_, _, ticket)
            instantiated[ticket] = (instantiated[ticket] or 0) + 1
            return {
                query = function(_, input)
                    queried[ticket] = (queried[ticket] or 0) + 1
                    if ticket == "script_translator@frequency" then
                        local items = opts.smart_items or {}
                        return {
                            iter = function()
                                local i = 0
                                return function()
                                    i = i + 1
                                    if items[i] then
                                        smart_pulls = smart_pulls + 1
                                        return items[i]
                                    end
                                end
                            end,
                        }
                    elseif ticket == "script_translator@translator" then
                        return make_iter_translation(opts.model_items or {})
                    elseif ticket == "table_translator@fixed" then
                        if opts.fixed_by_input then
                            return make_iter_translation(opts.fixed_by_input[input] or {})
                        end
                        return make_iter_translation(opts.fixed_items or {})
                    end
                    return nil
                end,
            }
        end,
    }

    ReverseLookup = function()
        return {
            lookup = function(_, text)
                return (opts.reverse_map and opts.reverse_map[text]) or ""
            end,
        }
    end

    local bools = opts.bools or {}
    local ints = opts.ints or {}
    local strings = opts.strings or {}
    local ctx_options = opts.ctx_options or {}
    local config = {
        get_bool = function(_, key) return bools[key] end,
        get_int = function(_, key) return ints[key] end,
        get_string = function(_, key) return strings[key] end,
    }
    local env = {
        name_space = opts.name_space or "with_reorder",
        engine = {
            context = {
                input = opts.context_input or opts.input,
                get_option = function(_, name) return ctx_options[name] or false end,
            },
            schema = { config = config },
        },
    }

    translator.init(env)
    local out = {}
    local co = coroutine.create(function()
        translator.func(opts.input, opts.seg or {}, env)
    end)
    while coroutine.status(co) ~= "dead" do
        local ok, cand = coroutine.resume(co)
        assert(ok, cand)
        if cand then
            out[#out + 1] = cand
            if opts.consume_limit and #out >= opts.consume_limit then
                break
            end
        end
    end
    local init_max_candidates = env.max_candidates
    local has_fixtranslator = env.fixtranslator ~= nil
    translator.fini(env)
    return {
        out = out,
        instantiated = instantiated,
        queried = queried,
        smart_pulls = smart_pulls,
        max_candidates = init_max_candidates,
        has_fixtranslator = has_fixtranslator,
    }
end

-- 1. Default mode: enable_model_candidate defaults to false, max_candidates defaults to 30,
--    fixtranslator is NOT instantiated, and only one script_translator query runs.
do
    local items = {
        make_cand("你好世界", "sentence", "ni hc ui jp"),
        make_cand("你好事件", "sentence", "ni hc ui jp"),
    }
    for i = 1, 50 do
        items[#items + 1] = make_cand("詞" .. i, "phrase", "ni hc")
    end
    local res = run_case({
        input = "nihcuijp",
        ints = { ["frequency/max_sentences"] = 2, ["menu/page_size"] = 6 },
        smart_items = items,
        model_items = { make_cand("模型句", "sentence", "ni hc ui jp") },
    })
    assert(res.max_candidates == 30, "expected default max_candidates == 30, got " .. tostring(res.max_candidates))
    assert(not res.has_fixtranslator, "fixtranslator must not be instantiated by default")
    assert(not res.instantiated["script_translator@translator"], "script_translator@translator must not be instantiated")
    assert(not res.queried["script_translator@translator"], "script_translator@translator must not be queried")
    assert(res.queried["script_translator@frequency"] == 1, "expected exactly 1 frequency query")
    assert(#res.out == 30, "expected output capped at 30, got " .. #res.out)
    assert(res.out[1].text == "你好世界" and res.out[1].type == "sentence")
    assert(res.out[2].text == "你好事件" and res.out[2].type == "sentence")
    assert(res.out[3].text == "詞1" and res.out[3].type == "phrase")
end

-- 2. Opt-in mode: enable_model_candidate = true restores fixtranslator and model candidate.
do
    local res = run_case({
        input = "nihcuijp",
        bools = { ["moran/enable_model_candidate"] = true },
        ints = { ["frequency/max_sentences"] = 2, ["menu/page_size"] = 6 },
        smart_items = {
            make_cand("你好世界", "sentence", "ni hc ui jp"),
            make_cand("你好事件", "sentence", "ni hc ui jp"),
            make_cand("你好", "phrase", "ni hc"),
        },
        model_items = { make_cand("模型句", "sentence", "ni hc ui jp") },
    })
    assert(res.has_fixtranslator, "fixtranslator should be instantiated when enabled")
    assert(res.instantiated["script_translator@translator"] == 1)
    assert(res.queried["script_translator@translator"] == 1)
    assert(res.out[1].text == "模型句" and res.out[1].type == "model", "expected model candidate first")
    assert(res.out[2].text == "你好世界" and res.out[2].type == "sentence")
    assert(res.out[3].text == "你好事件" and res.out[3].type == "sentence")
    assert(res.out[4].text == "你好" and res.out[4].type == "phrase")
end

-- 3. Completion buffering: bounded before sentences so sentences are never starved or delayed
--    behind excessive completions, while small completion counts preserve exact order.
do
    local items = {
        make_cand("整句一", "sentence", "ab cd"),
        make_cand("整句二", "sentence", "ab cd"),
    }
    for i = 1, 15 do
        items[#items + 1] = make_cand("補全" .. i, "completion", "ab cd")
    end
    items[#items + 1] = make_cand("普通詞", "phrase", "ab")
    local res = run_case({
        input = "abcd",
        ints = { ["frequency/max_sentences"] = 2, ["menu/page_size"] = 6 },
        smart_items = items,
    })
    -- At most 1 page (6) completions precede the 2 sentences, then remaining completions follow.
    for i = 1, 6 do
        assert(res.out[i].text == "補全" .. i and res.out[i].type == "completion")
    end
    assert(res.out[7].text == "整句一" and res.out[7].type == "sentence")
    assert(res.out[8].text == "整句二" and res.out[8].type == "sentence")
    assert(res.out[9].text == "補全7" and res.out[9].type == "completion")
    assert(res.out[#res.out].text == "普通詞")
end

-- 4. Sentence limit respects frequency/max_sentences and does not duplicate buffered sentences.
do
    local res = run_case({
        input = "nihcuijp",
        ints = { ["frequency/max_sentences"] = 2, ["moran/max_candidates"] = 2 },
        smart_items = {
            make_cand("整句一", "sentence", "ni hc ui jp"),
            make_cand("整句二", "sentence", "ni hc ui jp"),
            make_cand("整句三", "sentence", "ni hc ui jp"),
            make_cand("補全一", "completion", "ni hc ui jp"),
        },
    })
    assert(#res.out == 2)
    assert(res.out[1].text == "整句一" and res.out[2].text == "整句二")
    -- When max_candidates == 2 is filled by sentences, smart_iter should not be pulled a 3rd time.
    assert(res.smart_pulls == 2, "expected 2 smart pulls, got " .. res.smart_pulls)
end

-- 5. 4-key ijrq deferral and fixed-table injection remain intact.
do
    local res = run_case({
        input = "nihc",
        bools = {
            ["moran/ijrq/enable"] = true,
            ["moran/ijrq/show_hint"] = true,
            ["moran/inject_fixed_chars"] = true,
        },
        ints = {
            ["moran/ijrq/defer"] = 2,
            ["menu/page_size"] = 6,
        },
        smart_items = {
            make_cand("你", "phrase", "nihc"), -- has short code "n", should defer after 2 regular cands
            make_cand("擬", "phrase", "nihc"),
            make_cand("尼", "phrase", "nihc"),
            make_cand("泥", "phrase", "nihc"),
        },
        fixed_by_input = {
            nihc = { make_cand("匿", "table", "nihc") },
            n = { make_cand("你", "table", "n") },
        },
        reverse_map = { ["你"] = "n nihc" },
    })
    -- Order: first non-deferred smart ("擬"), then injected fixed char ("匿" with `F),
    -- then second non-deferred smart ("尼"), then deferred short-code char ("你" with comment "n"), then "泥".
    assert(res.out[1].text == "擬", "expected 擬 first, got " .. res.out[1].text)
    assert(res.out[2].text == "匿" and res.out[2].comment == "`F", "expected injected fixed char 匿 second")
    assert(res.out[3].text == "尼", "expected 尼 third, got " .. res.out[3].text)
    assert(res.out[4].text == "你" and res.out[4].comment == "n", "expected deferred short-code char 你 fourth")
    assert(res.out[5].text == "泥", "expected 泥 fifth, got " .. res.out[5].text)
end

-- 6. A leading delimiter belongs to the selected segment, including partial matches.
do
    local full = make_cand("好", "table", "hc")
    full._start, full._end = 2, 4
    local res = run_case({
        input = "'hc", context_input = "hc'hc", seg = { _start = 2, _end = 5 },
        fixed_by_input = { hc = { full } },
    })
    assert(res.out[1] == full and full._start == 2 and full._end == 5)
    local part = make_cand("好", "phrase", "hc")
    part._start, part._end = 2, 4
    res = run_case({
        input = "-hcui", context_input = "hc-hcui", seg = { _start = 2, _end = 7 },
        strings = { ["speller/delimiter"] = "-" },
        smart_items = { part },
    })
    assert(res.out[1] == part and part._end == 5, "do not consume the trailing syllable")
end

-- 7. Silent fixed characters still match a real phrase, including behind an unmatched PIN.
local reorder = require("moran.moran_reorder_filter")
local function reordered(items)
    local out = {}
    local co = coroutine.wrap(function()
        reorder.func(make_iter_translation(items), { reorder_threshold = 50 })
    end)
    for cand in co do out[#out + 1] = cand end
    return out
end

do
    local fixed = make_cand("好", "table", "hc")
    local smart = make_cand("好", "phrase", "hc", "nz")
    local res = run_case({
        input = "hc", bools = { ["moran/quick_code_indicator_skip_chars"] = true },
        fixed_items = { fixed }, smart_items = { smart },
    })
    assert(res.out[1] == fixed and fixed.comment == "`f")
    local pin = make_cand("号", "pinned", "hc")
    local out = reordered({ pin, fixed, smart })
    assert(#out == 2 and out[1] == pin and out[2] == smart)
    assert(smart.type == "phrase" and smart.comment == "nz")
    out = reordered({ fixed })
    assert(#out == 1 and out[1].comment == "")
end

-- 8. A punctuation PIN must take priority, even with a single matching candidate.
do
    local pin = make_cand("⌘", "pinned", "/dn")
    local first = make_cand("❖", "punct", "/dn")
    local second = make_cand("⌘", "punct", "/dn")
    local out = reordered({ pin, first, second })
    assert(#out == 2 and out[1] == second and second.type == "pinned" and out[2] == first)
    local only = make_cand("⌘", "punct", "/dn")
    out = reordered({ pin, only })
    assert(#out == 1 and out[1] == only and only.type == "pinned")
end

-- 9. Missing grammar .gram file logs a clear initialization warning, silent when present.
do
    local warnings = {}
    local prev_api, prev_log = rime_api, log
    local tmp_dir = os.tmpname()
    os.remove(tmp_dir)
    assert(os.execute('mkdir -p "' .. tmp_dir .. '"'))
    rime_api = {
        get_user_data_dir = function() return tmp_dir end,
        get_shared_data_dir = function() return tmp_dir end,
    }
    log = { warning = function(msg) warnings[#warnings + 1] = msg end }

    run_case({
        input = "hc",
        strings = { ["grammar/language"] = "wanxiang-lts-zh-hans" },
    })
    assert(#warnings == 1 and warnings[1]:find("wanxiang%-lts%-zh%-hans%.gram", 1) ~= nil,
        "expected missing grammar warning, got " .. tostring(warnings[1]))

    local gram_path = tmp_dir .. "/wanxiang-lts-zh-hans.gram"
    local f = assert(io.open(gram_path, "wb"))
    f:write("stub")
    f:close()
    warnings = {}
    run_case({
        input = "hc",
        strings = { ["grammar/language"] = "wanxiang-lts-zh-hans" },
    })
    assert(#warnings == 0, "expected no warning when grammar file exists")

    os.remove(gram_path)
    os.remove(tmp_dir)
    rime_api, log = prev_api, prev_log
end

print("ok: pseudo_moran translation, bounded buffering, ijrq, fixed injection, delimiters and PINs")
