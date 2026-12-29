--@amzxyz https://github.com/amzxyz/rime_wanxiang
--zamo_lookup: #设置归属于super_lookup.lua
  --tags: [ abc ]  # 检索当前tag的候选
  --key: "`"       # 输入中反查引导符
  --lookup: [ zamo_reverse ] #反查滤镜数据库
  --data_source: [ aux, db ] # 优先级：写在前面优先。即使只写db，只要开启enable_tone也能从注释获取声调。
  --enable_tone: true  #启用声调反查
  --max_scan: 120    # 反查最多扫描候选数，0 关闭

local DEFAULT_MAX_SCAN = 120

-- 工具函数：转义正则特殊字符
local function alt_lua_punc(s)
    return s and s:gsub('([%.%+%-%*%?%[%]%^%$%(%)%%])', '%%%1') or ''
end
-- 声调映射表
local tones_map = {
    ["ā"]="7", ["á"]="8", ["ǎ"]="9", ["à"]="0",
    ["ō"]="7", ["ó"]="8", ["ǒ"]="9", ["ò"]="0",
    ["ē"]="7", ["é"]="8", ["ě"]="9", ["è"]="0",
    ["ī"]="7", ["í"]="8", ["ǐ"]="9", ["ì"]="0",
    ["ū"]="7", ["ú"]="8", ["ǔ"]="9", ["ù"]="0",
    ["ǖ"]="7", ["ǘ"]="8", ["ǚ"]="9", ["ǜ"]="0"
}
-- 高性能 UTF8 长度获取
local function get_utf8_len(s)
    if utf8 and utf8.len then return utf8.len(s) end
    local _, count = string.gsub(s, "[^\128-\193]", "")
    return count
end
-- 提取声调数字 (无声调/轻声 -> 默认归为 0)
local function get_tone_from_pinyin(pinyin)
    if not pinyin or #pinyin == 0 then return nil end
    -- 带调元音均为双字节。遇到多个调号时沿用原表遍历的优先级。
    local tone
    for char in pinyin:gmatch("[\194-\223][\128-\191]") do
        local value = tones_map[char]
        if value then
            if tone and tone ~= value then
                for mark, t in pairs(tones_map) do
                    if pinyin:find(mark, 1, true) then return t end
                end
            end
            tone = value
        end
    end
    return tone or "0"
end

-- 规则加载
local function parse_and_separate_rules(schema_id)
    if not schema_id or #schema_id == 0 then return nil, nil end
    local schema = Schema(schema_id)
    if not schema then return nil, nil end
    local config = schema.config
    if not config then return nil, nil end
    local algebra_list = config:get_list('speller/algebra')
    if not algebra_list or algebra_list.size == 0 then return nil, nil end
    
    local main_rules, xlit_rules = {}, {}
    for i = 0, algebra_list.size - 1 do
        local rule = algebra_list:get_value_at(i).value
        if rule and #rule > 0 then
            if rule:match("^xlit/HSPZN/") then
                table.insert(xlit_rules, rule)
            else
                table.insert(main_rules, rule)
            end
        end
    end
    if #main_rules == 0 and #xlit_rules == 0 then return nil, nil end
    return main_rules, xlit_rules
end

local function get_schema_rules(env)
    local config = env.engine.schema.config
    local db_list = config:get_list("zamo_lookup/lookup")
    if not db_list or db_list.size == 0 then return {}, {} end
    local schema_id = db_list:get_value_at(0).value
    if not schema_id or #schema_id == 0 then return {}, {} end
    local main_rules, xlit_rules = parse_and_separate_rules(schema_id)
    if not main_rules and not xlit_rules then return {}, {} end
    return main_rules or {}, xlit_rules or {}
end

local function add_unique(group, seen, code)
    if code and code ~= "" and not seen[code] then
        seen[code] = true
        group[#group + 1] = code
    end
end

local function add_pairs(group, seen, code, allow_variant)
    if #code % 2 ~= 0 or not code:match("^%l+$") then return end
    -- 只把对齐的 jv/qv/xv/yv 转为 ju/qu/xu/yu。
    if allow_variant and code:find("[jqxy]v") then
        local variant = code:gsub("..", function(pair)
            if pair:match("^[jqxy]v$") then return pair:sub(1, 1) .. "u" end
        end)
        add_unique(group, seen, variant)
    end
    add_unique(group, seen, (code:gsub("(.).", "%1")))
end

-- 直接写入每字的去重结果，不再为每个读音各建两组中间列表和集合。
local function build_reverse_group(env, text)
    local main, seen = {}, {}
    local xlit, seen_xlit = {}, {}
    for _, db in ipairs(env.db_table) do
        local code = db:lookup(text)
        if code and code ~= "" then
            for part in code:gmatch("%S+") do
                local a, b = part:match("^([^']+)'([^']+)$")
                if a then add_unique(main, seen, a:sub(1, 1) .. b:sub(1, 1)) end
                if part:match("^%l+$") then
                    add_unique(main, seen, part)
                    add_pairs(main, seen, part, false)
                end
                if part:match("^%u+$") then
                    if env.xlit_projection then
                        add_unique(xlit, seen_xlit, env.xlit_projection:apply(part, true))
                    end
                elseif env.main_projection then
                    local p = env.main_projection:apply(part, true)
                    if p and p ~= "" then
                        add_unique(main, seen, p)
                        add_pairs(main, seen, p, true)
                    end
                end
            end
        end
    end
    return main, xlit
end

-- 分别限制字符反查、整词序列和注释缓存，避免达到阈值后整批清空。
local function new_cache(limit)
    return { values = {}, queue = {}, head = 1, limit = limit }
end

local function cache_put(cache, key, value)
    if cache.values[key] ~= nil then
        cache.values[key] = value
        return
    end
    local queue = cache.queue
    if #queue < cache.limit then
        queue[#queue + 1] = key
    else
        local head = cache.head
        cache.values[queue[head]] = nil
        queue[head] = key
        cache.head = head % cache.limit + 1
    end
    cache.values[key] = value
end

-- 数组部分供匹配使用，字符串键供声调判定使用。
-- 单字保留全部码。多字词只用非纯数字码，DB 多字词还有三码限制。
local function add_code(group, code, phrase, db)
    if code == "7" or code == "8" or code == "9" or code == "0" then
        group[code] = true
    end
    if not phrase or ((not db or #code <= 3) and not code:match("^%d+$")) then
        group[#group + 1] = code
    end
end

local function get_char_codes(env, char)
    local cache = env._db_cache
    local entry = cache.values[char]
    if entry then return entry end

    local main, xlit = build_reverse_group(env, char)
    -- nil 表示缺码，空表表示存在编码但没有可参与模糊匹配的码。
    local phrase = #main > 0 and {} or nil
    for i = 1, #main do
        local code = main[i]
        add_code(phrase, code, true, true)
        if phrase[code] then main[code] = true end
    end
    for i = 1, #xlit do add_code(main, xlit[i], false, true) end
    entry = { main = phrase, combined = #main > 0 and main or nil }
    cache_put(cache, char, entry)
    return entry
end

local function get_db_sequence(env, text, length)
    local cache = env._word_cache
    local sequence = cache.values[text]
    if sequence then return sequence end
    sequence = {}
    if length == 1 then
        sequence[1] = get_char_codes(env, text).combined
    else
        local i = 0
        for _, cp in utf8.codes(text) do
            i = i + 1
            sequence[i] = get_char_codes(env, utf8.char(cp)).main
        end
    end
    cache_put(cache, text, sequence)
    return sequence
end

local function group_match(group, key)
    if not group then return false end
    for i = 1, #group do
        if group[i]:sub(1, #key) == key then return true end
    end
    return false
end

-- 每个字只选一组码。已经匹配的输入前缀越长，后续要匹配的后缀越短。
-- 后续每一步都保持这种包含关系，因此只需记录各备选码能到达的最远位置。
-- 同一个字的不同读音必须从同一个 pos 出发，不能拼在一起。
local function match_phrase(sequence, key)
    local len = #key
    if len == 0 then return true end
    local pos = 1
    for i = 1, #sequence do
        local group = sequence[i]
        if group then
            if #group == 0 then return false end
            local best = pos
            for j = 1, #group do
                local code = group[j]
                local next_pos = pos
                for k = 1, #code do
                    if code:byte(k) == key:byte(next_pos) then
                        next_pos = next_pos + 1
                        if next_pos > len then return true end
                    end
                end
                if next_pos > best then best = next_pos end
            end
            pos = best
        end
    end
    return false
end

-- 解析输入中的反查分隔点。
-- 兼容动态获取的造词前缀：如果输入以 bypass_prefix 开头，则跳过它，只把后续反查引导符当作筛选分隔点。
local function split_lookup_input(input, key, bypass_prefix)
    if not input or input == "" or not key or key == "" then return nil end

    local scan_from = 1
    -- 如果有配置造词前缀，且当前输入是以它开头，就把扫描起点后移
    if bypass_prefix and bypass_prefix ~= "" and input:sub(1, #bypass_prefix) == bypass_prefix then
        scan_from = #bypass_prefix + 1
    end

    local s_start, s_end = nil, nil
    local from = scan_from
    while true do
        local s, e = input:find(key, from, true)
        if not s then break end
        s_start, s_end = s, e
        from = s + 1
    end

    if not s_start then return nil end

    local code = input:sub(1, s_start - 1)
    local fuma = input:sub(s_end + 1)
    return code, fuma, s_start, s_end
end

local function parse_segment(part, phrase, enable_tone)
    local group = {}
    local split = part:find(";", 1, true)
    if split then
        for c in part:sub(split + 1):gmatch("[^,]+") do
            local trimmed = c:match("^%s*(.-)%s*$")
            if trimmed ~= "" then add_code(group, trimmed, phrase, false) end
        end
    end
    if enable_tone then
        local tone = get_tone_from_pinyin(split and part:sub(1, split - 1) or part)
        if tone then add_code(group, tone, phrase, false) end
    end
    return group
end

local function parse_comment_codes(comment, pattern, length, enable_tone)
    if length == 1 then return {parse_segment(comment, false, enable_tone)} end
    local result = {}
    for part in comment:gmatch(pattern) do
        if #result == length then return false end
        result[#result + 1] = parse_segment(part, true, enable_tone)
    end
    return #result == length and result or false
end

local function get_comment_codes(env, cand, length)
    local genuine = cand:get_genuine()
    local comment = genuine and genuine.comment
    if not comment or comment == "" then return false end
    -- 拆分只依赖注释与字数。同音同码的候选可复用同一份结果。
    local key = length .. ":" .. comment
    local cache = env._comment_cache
    local codes = cache.values[key]
    if codes == nil then
        codes = parse_comment_codes(comment, env.comment_split_ptrn, length, env.enable_tone)
        cache_put(cache, key, codes)
    end
    return codes
end

-- 只在轮到 aux 或 DB 需要借声调时读取注释。false 也缓存，避免再次读取。
local function match_source(env, cand, text, length, key, tones)
    local aux, db
    local sources = env.data_sources
    for i = 1, #sources do
        local source = sources[i]
        local seq
        if source == "aux" then
            if aux == nil then aux = get_comment_codes(env, cand, length) end
            seq = aux
        elseif source == "db" and env.has_db then
            db = db or get_db_sequence(env, text, length)
            seq = db
        end
        if seq then
            if tones then
                for k = 1, #tones do
                    if k > #seq then break end
                    local tone = tones[k]
                    if not (seq[k] and seq[k][tone]) then
                        if source ~= "db" then goto next_source end
                        if aux == nil then aux = get_comment_codes(env, cand, length) end
                        if not (aux and aux[k] and aux[k][tone]) then goto next_source end
                    end
                end
            end
            if length == 1 then
                if group_match(seq[1], key) then return i end
            elseif match_phrase(seq, key) then
                return i
            end
        end
        ::next_source::
    end
end

local f = {}

function f.init(env)
    local config = env.engine.schema.config
    
    -- 1. 开启声调
    env.enable_tone = config:get_bool('zamo_lookup/enable_tone')
    if env.enable_tone == nil then env.enable_tone = true end

    local max_scan = config:get_int('zamo_lookup/max_scan')
    env.max_scan = max_scan ~= nil and max_scan or DEFAULT_MAX_SCAN

    -- 2. 读取数据源
    local sources_list = config:get_list('zamo_lookup/data_source')
    env.data_sources = {}
    
    local config_has_aux_source = false
    env.has_db = false
    
    if sources_list and sources_list.size > 0 then
        for i = 0, sources_list.size - 1 do
            local s = sources_list:get_value_at(i).value
            table.insert(env.data_sources, s)
            if s == 'aux' then config_has_aux_source = true end
            if s == 'db' then env.has_db = true end
        end
    else
        env.data_sources = { 'aux', 'db' }
        config_has_aux_source = true
        env.has_db = true
    end

    -- 仅在可能读取注释的配置下准备分隔规则，具体解析留到匹配时。
    env.has_comment = config_has_aux_source or env.enable_tone

    env.db_table = nil
    if env.has_db then
        local db_list = config:get_list("zamo_lookup/lookup")
        if db_list and db_list.size > 0 then
            env.db_table = {}
            for i = 0, db_list.size - 1 do
                table.insert(env.db_table, ReverseLookup(db_list:get_value_at(i).value))
            end
            local main_rules, xlit_rules = get_schema_rules(env)
            env.main_projection = (type(main_rules) == 'table' and #main_rules > 0) and Projection() or nil
            if env.main_projection then env.main_projection:load(main_rules) end
            env.xlit_projection = (type(xlit_rules) == 'table' and #xlit_rules > 0) and Projection() or nil
            if env.xlit_projection then env.xlit_projection:load(xlit_rules) end
        else
            env.has_db = false
        end
    end

    if env.has_comment then
        local delimiter = config:get_string('speller/delimiter') or " '"
        if delimiter == "" then delimiter = " " end
        env.comment_split_ptrn = "[^" .. alt_lua_punc(delimiter) .. "]+"
    end

    env.search_key_str = config:get_string('zamo_lookup/key') or '`'
    env.search_key_alt = alt_lua_punc(env.search_key_str)
    env.bypass_prefix = config:get_string('add_user_dict/prefix')

    local tag = config:get_list('zamo_lookup/tags')
    if tag and tag.size > 0 then
        env.tag = {}
        for i = 0, tag.size - 1 do
            table.insert(env.tag, tag:get_value_at(i).value)
        end
    else
        env.tag = { 'abc' }
    end

    env.notifier = env.engine.context.select_notifier:connect(function(ctx)
        local input = ctx.input
        local code, fuma = split_lookup_input(input, env.search_key_str, env.bypass_prefix)
        if (not code or #code == 0) then return end

        local preedit = ctx:get_preedit()
        local no_search_string = code
        local preedit_text = (preedit and preedit.text) or ""
        local edit = select(1, split_lookup_input(preedit_text, env.search_key_str, env.bypass_prefix))
        if edit and edit:match('[%w/]') then
            ctx.input = no_search_string .. env.search_key_str
        else
            ctx.input = no_search_string
            env.commit_code = no_search_string
            ctx:commit()
        end
    end)

    env._db_cache = new_cache(2048)
    env._word_cache = new_cache(1024)
    env._comment_cache = new_cache(2048)
end

function f.func(input, env)
    local context = env.engine.context
    local ctx_input = context.input
    local _, fuma, _, s_end = split_lookup_input(ctx_input, env.search_key_str, env.bypass_prefix)
    if not fuma or fuma == "" or #env.data_sources == 0 then
        for cand in input:iter() do yield(cand) end
        return
    end

    local seg = context.composition:back()
    if not seg or not f.tags_match(seg, env) then
        for cand in input:iter() do yield(cand) end
        return
    end

    local clean_fuma = fuma
    local tones
    if fuma:find("[7890]") then
        clean_fuma = fuma:gsub("[7890]", "")
        if env.enable_tone then
            tones = {}
            for t in fuma:gmatch("[7890]") do tones[#tones + 1] = t end
        end
    end

    local chars_first = context:get_option("char_priority")
    local sources = #env.data_sources
    local buckets = {}
    for i = 1, sources do buckets[i] = {} end
    local words = {}
    local max_len = 0
    local has_any_match = false
    local max_scan = env.max_scan
    if max_scan == nil then max_scan = DEFAULT_MAX_SCAN end
    local scanned = 0

    for cand in input:iter() do
        scanned = scanned + 1
        do
            if cand.type == "sentence" then goto skip end
            local cand_text = cand.text
            local first = cand_text:byte(1)
            if not first or first < 128 then goto skip end
            local len = get_utf8_len(cand_text)
            if not len or len == 0 then goto skip end
            local idx = match_source(env, cand, cand_text, len, clean_fuma, tones)
            if idx then
                has_any_match = true
                if chars_first and len > 1 then
                    -- 原单字优先模式下，词组维持上游顺序，跨来源不重排。
                    words[#words + 1] = cand
                elseif chars_first and idx == 1 then
                    yield(cand)
                else
                    local group = buckets[idx][len]
                    if not group then
                        group = {}
                        buckets[idx][len] = group
                    end
                    group[#group + 1] = cand
                    if len > max_len then max_len = len end
                end
            end
            ::skip::
        end
        if max_scan > 0 and scanned >= max_scan then break end
    end

    -- 词优先必须看完整个输入，才能保证晚到的长词排在前面。
    for len = max_len, 1, -1 do
        for i = 1, sources do
            local bucket = buckets[i][len]
            if bucket then
                for j = 1, #bucket do yield(bucket[j]) end
            end
        end
    end
    for i = 1, #words do yield(words[i]) end

    if not has_any_match and tones and #clean_fuma > 0 and env.has_db and env.db_table then
        for _, db_obj in ipairs(env.db_table) do
            local res_str = db_obj:lookup(clean_fuma)
            if res_str and #res_str > 0 then
                for word in res_str:gmatch("%S+") do
                    local cand = Candidate("zamo_shadow", s_end, #ctx_input, word, "")
                    cand.quality = 1 
                    yield(cand)
                end
            end
        end
    end
end

function f.tags_match(seg, env)
    for _, v in ipairs(env.tag) do if seg.tags[v] then return true end end
    return false
end

function f.fini(env)
    if env.notifier then env.notifier:disconnect() end
    env.db_table = nil
    env.notifier = nil
    env._db_cache = nil
    env._word_cache = nil
    env._comment_cache = nil
    env.main_projection = nil
    env.xlit_projection = nil
end

return f