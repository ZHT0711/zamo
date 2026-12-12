-- 使用触发键对双拼进行形码的输入
-- 参考: https://github.com/HowcanoeWang/rime-lua-aux-code
-- 
-- 功能特性：
-- 1. 支持数据库和内存两种存储模式，可通过配置切换
-- 2. 可自定义触发键，默认为分号";"
-- 3. 支持设置辅助码注释显示方式（始终显示/触发后显示/始终不显示）
-- 4. 支持单字优先和词组优先两种候选排序模式，开关名字为char_priority
-- 5. 自动检测辅助码文件变化并重建数据库
-- 6. 支持多方案辅助码文件，根据name_space自动选择
-- 7. 持续选词上屏时保持辅助码分隔符存在
-- 8. 支持用触发键分割辅助码，依次匹配词组中的每个字
-- 9. 支持辅助码触发后仅输出词语（过滤单字候选），单字候选完全跳过辅助码计算，提升触发后的候选性能
-- 
-- 配置示例：
--   aux_code:
--     storage: "db"           # 存储模式：db=数据库，text=内存
--     trigger_word: ";"       # 触发键
--     show_aux_notice: "always" # 显示辅助码注释方式：always=总是显示，trigger=触发后显示，none=始终不显示
--     phrase_only: true        # 辅助码触发后是否只输出词语，过滤掉单字候选（默认false，不影响主输入模式）

local AuxFilter = {}
local userdb = require("lib/userdb")
local zamo = require("zamo")

-- 配置项默认值
local DEFAULT_CONFIG = {
    storage = "db",           -- 存储模式：db=数据库，text=内存
    trigger_word = ";",       -- 触发键
    show_aux_notice = "always", -- 显示辅助码注释方式
    phrase_only = false       -- 辅助码触发后是否只输出词语，过滤单字候选
}

-- Lua 5.3 及以上可直接使用整数位运算。旧运行时沿用原来的哈希算法。
local native_hash_chunk = (loadstring or load)([[
    return function(hash, chunk)
        for i = 1, #chunk do
            hash = ((hash ~ chunk:byte(i)) * 0x01000193) & 0xFFFFFFFF
        end
        return hash
    end
]])
local hash_chunk
if native_hash_chunk then
    hash_chunk = native_hash_chunk()
else
    local bit = require("lib/bit")
    function hash_chunk(hash, chunk)
        for i = 1, #chunk do
            hash = bit.bxor(hash, chunk:byte(i))
            hash = (hash * 0x01000193) % 0x100000000
            hash = bit.band(hash, 0xFFFFFFFF)
        end
        return hash
    end
end

-- FNV-1a 文件哈希用于检测辅码文件是否发生变化。
local function calculate_file_hash(filepath)
    local file, close_file, actual_path = zamo.load_file_with_fallback(filepath, "rb")
    if not file then return nil end

    local hash = 0x811C9DC5
    while true do
        local chunk = file:read(4096)
        if not chunk then break end
        hash = hash_chunk(hash, chunk)
    end

    close_file()
    return string.format("%08x", hash)
end

local function alt_lua_punc(s)
    if s then
        return s:gsub('([%.%+%-%*%?%[%]%^%$%(%)%%])', '%%%1')
    else
        return ''
    end
end

-- 元数据键
local META_KEY = {
    file_hash = "file_hash",
}

local AUX_CODE_CACHE_LIMIT = 8192
local AUX_SLOT_CACHE_LIMIT = 4096
local FULL_AUX_CACHE_LIMIT = 4096
local COMMENT_CACHE_LIMIT = 4096

-- 触发后最多保留 60 项。phrase_only 跳过的单字与原来一样不计入此限额。
local MAX_PROCESSED_AFTER_TRIGGER = 60

-- The filter runs once per keystroke and visits every candidate. Keep its
-- static dictionary results bounded so a long-running input method stays fast.
local function cache_put(env, cache_name, queue_name, head_name, limit, key, value)
    local cache = env[cache_name]
    if cache[key] ~= nil then
        cache[key] = value
        return
    end
    local queue = env[queue_name]
    if #queue < limit then
        queue[#queue + 1] = key
    else
        -- 固定大小的环形队列：淘汰时不再复制整个队列。
        local head = env[head_name]
        cache[queue[head]] = nil
        queue[head] = key
        env[head_name] = head % limit + 1
    end
    cache[key] = value
end

-- 从文件加载数据到内存
local function load_memory_dict(env, filename)
    env.memory_aux_code = {}
    
    local file, close_file = zamo.load_file_with_fallback(filename, "r")
    if not file then
        return {}
    end

    for line in file:lines() do
        line = line:match("[^\r\n]+") or ""
        local key, value = line:match("([^=]+)=(.+)")
        if key and value then
            if env.memory_aux_code[key] then
                env.memory_aux_code[key] = env.memory_aux_code[key] .. " " .. value
            else
                env.memory_aux_code[key] = value
            end
        end
    end
    close_file()
    
    return env.memory_aux_code
end

-- 从文件初始化数据库
local function init_db_from_file(env, filename)
    local aux_db = env.aux_db
    local file, close_file = zamo.load_file_with_fallback(filename, "r")
    if not file then
        return
    end

    for line in file:lines() do
        line = line:match("[^\r\n]+") or ""
        local key, value = line:match("([^=]+)=(.+)")
        if key and value then
            local db_key = env.current_aux_file .. ":" .. key
            local existing = aux_db:fetch(db_key) or ""
            if existing ~= "" then
                existing = existing .. " " .. value
            else
                existing = value
            end
            aux_db:update(db_key, existing)
        end
    end
    close_file()
end

function AuxFilter.init(env)
    local engine = env.engine
    local config = engine.schema.config

    -- 读取存储模式配置
    env.storage_mode = config:get_string("aux_code/storage") or DEFAULT_CONFIG.storage
    
    -- 设置默认触发键为分号，并从配置中读取自定义的触发键
    env.trigger_key = config:get_string("aux_code/trigger_word") or DEFAULT_CONFIG.trigger_word
    env.trigger_key_string = alt_lua_punc(env.trigger_key)
    
    -- 设定是否显示辅助码，默认为显示
    env.show_aux_notice = config:get_string("aux_code/show_aux_notice") or DEFAULT_CONFIG.show_aux_notice

    -- 是否在辅助码触发后只输出词语（过滤单字候选，单字不参与辅助码计算，提升性能）
    local phrase_only_cfg = config:get_bool("aux_code/phrase_only")
    if phrase_only_cfg == nil then
        phrase_only_cfg = DEFAULT_CONFIG.phrase_only
    end
    env.phrase_only = phrase_only_cfg

    env.aux_code_cache = {}
    env.aux_code_cache_queue = {}
    env.aux_code_cache_head = 1
    env.aux_slot_cache = {}
    env.aux_slot_cache_queue = {}
    env.aux_slot_cache_head = 1
    env.full_aux_cache = {}
    env.full_aux_cache_queue = {}
    env.full_aux_cache_head = 1
    env.comment_cache = {}
    env.comment_cache_queue = {}
    env.comment_cache_head = 1

    -- 确定辅助码文件
    local filename = "lua/aux_code/ZRM_Aux-code.txt"
    if env.name_space and env.name_space ~= "" then
        local custom_filename = "lua/aux_code/" .. env.name_space .. ".txt"
        local custom_file_path = zamo.get_filename_with_fallback(custom_filename)
        if custom_file_path and zamo.file_exists(custom_file_path) then
            filename = custom_filename
        end
    end
    
    env.current_aux_file = filename:match("([^/]+)%.txt$") or "ZRM_Aux-code"
    env.aux_db_prefix = env.current_aux_file .. ":"
    
    -- 初始化数据库引用
    env.aux_db = nil
    
    if env.storage_mode == "db" then
        local aux_db = userdb.LevelDb("lua/aux_code")
        env.aux_db = aux_db
        aux_db:open()
        
        local needs_rebuild = false
        local file_hash = calculate_file_hash(filename) or ""
        local stored_file_hash = aux_db:meta_fetch(env.current_aux_file .. ":" .. META_KEY.file_hash)
        if stored_file_hash ~= file_hash then
            needs_rebuild = true
        end
        
        if needs_rebuild then
            aux_db:query_with(env.current_aux_file .. ":", function(key, value)
                aux_db:erase(key)
            end)
            init_db_from_file(env, filename)
            aux_db:meta_update(env.current_aux_file .. ":" .. META_KEY.file_hash, file_hash)
        end
        
        aux_db:close()
        aux_db:open_read_only()
    else
        env.memory_aux_code = load_memory_dict(env, filename)
    end

    -- 持续选词上屏，保持辅助码分隔符存在
    env.notifier = engine.context.select_notifier:connect(function(ctx)
        local input = ctx.input
        local no_aux = input:match('^(.-)' .. env.trigger_key_string)
        if not no_aux or #no_aux == 0 then return end

        local preedit = ctx:get_preedit()
        local edit = preedit.text:match('^(.-)' .. env.trigger_key_string)
        if edit and edit:match('[%w/]') then
            ctx.input = no_aux .. env.trigger_key
        else
            ctx.input = no_aux
            ctx:commit()
        end
    end)
end

function AuxFilter.get_aux_code(env, char)
    -- 内存词典已经是哈希表，不必为查无此词的情况再维护一份队列。
    if env.storage_mode ~= "db" then return env.memory_aux_code[char] end
    local cached = env.aux_code_cache[char]
    if cached ~= nil then
        return cached or nil
    end

    if not env.current_aux_file then return nil end
    local code = env.aux_db:fetch(env.aux_db_prefix .. char)
    cache_put(env, "aux_code_cache", "aux_code_cache_queue", "aux_code_cache_head",
        AUX_CODE_CACHE_LIMIT, char, code or false)
    return code
end

local function table_keys(t)
    local keys = {}
    for key, _ in pairs(t) do
        table.insert(keys, key)
    end
    return keys
end

function AuxFilter.fullAux(env, word)
    local cached = env.full_aux_cache[word]
    if cached ~= nil then
        return cached
    end

    local fullAuxCodes = {}
    local charIndex = 0
    for _, codePoint in utf8.codes(word) do
        local char = utf8.char(codePoint)
        local charSlots = env.aux_slot_cache[char]
        if charSlots == nil then
            local charAuxCodes = AuxFilter.get_aux_code(env, char)
            if charAuxCodes and #charAuxCodes == 2 and not charAuxCodes:find("%s") then
                -- 最常见的单组双码无需构造两份去重集合。
                charSlots = {charAuxCodes:sub(1, 1), charAuxCodes:sub(2, 2)}
            elseif charAuxCodes then
                charSlots = {}
                for code in charAuxCodes:gmatch("%S+") do
                    for i = 1, #code do
                        charSlots[i] = charSlots[i] or {}
                        charSlots[i][code:sub(i, i)] = true
                    end
                end
                for i, chars in pairs(charSlots) do
                    charSlots[i] = table.concat(table_keys(chars), "")
                end
            else
                charSlots = false
            end
            cache_put(env, "aux_slot_cache", "aux_slot_cache_queue", "aux_slot_cache_head",
                AUX_SLOT_CACHE_LIMIT, char, charSlots)
        end

        if charSlots then
            local base = charIndex * 2
            for i, chars in pairs(charSlots) do
                fullAuxCodes[base + i] = chars
            end
            charIndex = charIndex + 1
        end
    end

    cache_put(env, "full_aux_cache", "full_aux_cache_queue", "full_aux_cache_head",
        FULL_AUX_CACHE_LIMIT, word, fullAuxCodes)
    return fullAuxCodes
end

-- 辅助码注释字符串按词缓存，避免同一个词每次按键都重新拼接一遍
function AuxFilter.get_comment(env, word, auxCodes, fullAuxCodes)
    local cached = env.comment_cache[word]
    if cached ~= nil then
        return cached or nil
    end

    local comment = nil
    if auxCodes and #auxCodes > 0 then
        comment = auxCodes:gsub(' ', ',')
    elseif #fullAuxCodes >= 1 then
        local parts_comment = {}
        local i = 1
        while i <= #fullAuxCodes do
            local group = (fullAuxCodes[i] or "") .. (fullAuxCodes[i + 1] or "")
            table.insert(parts_comment, group)
            i = i + 2
        end
        comment = table.concat(parts_comment, "/")
    end

    cache_put(env, "comment_cache", "comment_cache_queue", "comment_cache_head",
        COMMENT_CACHE_LIMIT, word, comment or false)
    return comment
end

-- 辅助函数：按触发键分割后的片段，依次匹配候选词中的每个字
local function match_by_parts(charCount, parts, fullAuxCodes)
    for i, part in ipairs(parts) do
        if i > charCount then break end   -- 忽略超出字数的片段
        local base = (i - 1) * 2
        local slot1 = fullAuxCodes[base + 1]
        local slot2 = fullAuxCodes[base + 2]
        if not slot1 and not slot2 then return false end
        if #part == 1 then
            local found = (slot1 and slot1:find(part, 1, true)) or (slot2 and slot2:find(part, 1, true))
            if not found then return false end
        else
            local firstChar = part:sub(1,1)
            local secondChar = part:sub(2,2)
            if not (slot1 and slot1:find(firstChar, 1, true)) then return false end
            if not (slot2 and slot2:find(secondChar, 1, true)) then return false end
        end
    end
    return true
end

function AuxFilter.match(fullAux, auxStr)
    if #fullAux == 0 then return false end
    local maxSlot = #fullAux
    local charCount = math.ceil(maxSlot / 2)
    local first, second = auxStr:sub(1, 1), auxStr:sub(2, 2)
    for c = 0, charCount - 1 do
        local base = c * 2
        local slot1 = fullAux[base + 1]
        local slot2 = fullAux[base + 2]
        local firstKeyMatched = slot1 and slot1:find(first) ~= nil
        if #auxStr == 1 then
            if firstKeyMatched then return true end
        else
            local secondKeyMatched = slot2 and slot2:find(second) ~= nil
            if firstKeyMatched and secondKeyMatched then return true end
        end
    end
    return false
end

function AuxFilter.matchSecondOnly(fullAux, auxStr)
    if #fullAux == 0 or #auxStr ~= 1 then return false end
    local maxSlot = #fullAux
    local charCount = math.ceil(maxSlot / 2)
    for c = 0, charCount - 1 do
        local base = c * 2
        local slot1 = fullAux[base + 1]
        local slot2 = fullAux[base + 2]
        local firstKeyMatched = slot1 and slot1:find(auxStr) ~= nil
        local secondKeyMatched = slot2 and slot2:find(auxStr) ~= nil
        if (not firstKeyMatched) and secondKeyMatched then return true end
    end
    return false
end

-- 匹配条件每轮只拆一次。普通字母可直接比较单值码位，多值才查找。
-- 其它字符继续走旧的 Lua 模式匹配，保留已有标点的语义。
local function match_single_rank(slots, key, phrase, plain)
    local rank = 0
    for i = 1, #slots, 2 do
        local a, b = slots[i], slots[i + 1]
        if plain then
            if a == key or (a and #a > 1 and a:find(key, 1, true)) then return 1 end
            if b == key or (b and #b > 1 and b:find(key, 1, true)) then
                if phrase then return 1 end
                rank = 2
            end
        else
            if a and a:find(key) then return 1 end
            if b and b:find(key) then rank = 2 end
        end
    end
    return rank
end

local function match_pair(slots, first, second)
    for i = 1, #slots, 2 do
        local a = slots[i]
        if a == first or (a and #a > 1 and a:find(first, 1, true)) then
            local b = slots[i + 1]
            if b == second or (b and #b > 1 and b:find(second, 1, true)) then
                return 1
            end
        end
    end
    return 0
end

-- 候选真正交给下游时再做整词查询、注释拼接与 Shadow 包装。
local function annotate(env, cand)
    local word = cand.text
    local comment = env.comment_cache[word]
    if comment == nil then
        local codes = AuxFilter.get_aux_code(env, word)
        local slots
        if not codes or #codes == 0 then slots = AuxFilter.fullAux(env, word) end
        comment = AuxFilter.get_comment(env, word, codes, slots)
    end
    if not comment then return cand end

    if cand:get_dynamic_type() == "Shadow" then
        local original = cand:get_genuine()
        return ShadowCandidate(original, original.type, word,
            original.comment .. cand.comment .. '(' .. comment .. ')')
    end
    cand.comment = cand.comment .. '(' .. comment .. ')'
    return cand
end

local function emit_bucket(env, bucket, show)
    if not bucket then return end
    for i = 1, #bucket do
        local cand = bucket[i]
        yield(show and annotate(env, cand) or cand)
    end
end

-- 主输入始终显示注释时，仍须把 sentence/model 放在最后。
local function annotate_main(input, env)
    local sentences
    for cand in input:iter() do
        local kind = cand.type
        if kind == 'sentence' or kind == 'model' then
            sentences = sentences or {}
            sentences[#sentences + 1] = cand
        else
            yield(annotate(env, cand))
        end
    end
    emit_bucket(env, sentences, true)
end

local function parse_aux(env, input_code)
    local tail = input_code:match(env.trigger_key_string .. "([^,]+)")
    if not tail then return nil end
    if not tail:find(env.trigger_key, 1, true) then return tail:sub(1, 2) end
    local parts = {}
    for part in tail:gmatch("[^" .. env.trigger_key .. "]+") do
        parts[#parts + 1] = part:sub(1, 2)
    end
    if #parts > 0 then return nil, parts end
end

function AuxFilter.func(input, env)
    local context = env.engine.context
    local code = context.input
    if not code:find(env.trigger_key, 1, true) then
        if env.show_aux_notice == "always" then
            annotate_main(input, env)
        else
            for cand in input:iter() do yield(cand) end
        end
        return
    end

    local key, parts = parse_aux(env, code)
    local needs_match = key or parts
    local single = key and #key == 1
    local plain = key and key:match("^%w+$")
    local first, second
    if plain and not single then first, second = key:sub(1, 1), key:sub(2, 2) end
    local full_cache = env.full_aux_cache
    local chars_first = needs_match and context:get_option("char_priority")
    local show = env.show_aux_notice ~= "none"
    local phrase_only = env.phrase_only
    -- 最高优先级的候选一旦命中，后面的候选就不可能插到它前面。
    -- 词优先时为 词、首码字、次码字，字优先时为 首码字、次码字、词。
    local phrase_rank = chars_first and 3 or 1
    local char_offset = chars_first and 0 or 1
    local pending = {}
    local count = 0

    for cand in input:iter() do
        local kind = cand.type
        local rank = 1
        if kind == "sentence" or kind == "model" then
            rank = 5
        elseif needs_match or phrase_only then
            local word = cand.text
            -- 传统模式只关心是否为单字；一个合法 UTF-8 字符最多占 4 字节。
            local len = not parts and #word > 4 and 2 or utf8.len(word) or #word
            if phrase_only and len <= 1 then goto skip end
            if needs_match then
                local slots = full_cache[word] or AuxFilter.fullAux(env, word)
                local matched
                if parts then
                    matched = match_by_parts(len, parts, slots) and 1 or 0
                elseif single then
                    matched = match_single_rank(slots, key, len > 1, plain)
                elseif plain then
                    matched = match_pair(slots, first, second)
                else
                    matched = AuxFilter.match(slots, key) and 1 or 0
                end
                if matched == 0 then
                    rank = 4
                elseif len > 1 then
                    rank = phrase_rank
                else
                    rank = char_offset + matched
                end
            end
        end

        if rank == 1 then
            yield(show and annotate(env, cand) or cand)
        else
            local bucket = pending[rank]
            if not bucket then
                bucket = {}
                pending[rank] = bucket
            end
            bucket[#bucket + 1] = cand
        end
        count = count + 1
        if count == MAX_PROCESSED_AFTER_TRIGGER then break end
        ::skip::
    end
    for rank = 2, 5 do emit_bucket(env, pending[rank], show) end
end

function AuxFilter.fini(env)
    if env.notifier then
        env.notifier:disconnect()
        env.notifier = nil
    end
    env.aux_db = nil
    env.memory_aux_code = nil
    for _, name in ipairs({"aux_code_cache", "aux_slot_cache", "full_aux_cache", "comment_cache"}) do
        env[name] = nil
        env[name .. "_queue"] = nil
        env[name .. "_head"] = nil
    end
end

return AuxFilter

-- Local Variables:
-- lua-indent-level: 4
-- End:
