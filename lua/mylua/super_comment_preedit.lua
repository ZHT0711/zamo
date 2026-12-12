--@namzxyz https://github.com/amzxyz/rime_wanxiang
-- 2026-10-17: 静态拆分词典采用有界正/负结果缓存。

local zamo = require('zamo')

local tone_map = {
    ['ā']='a', ['á']='a', ['ǎ']='a', ['à']='a',
    ['ē']='e', ['é']='e', ['ě']='e', ['è']='e',
    ['ī']='i', ['í']='i', ['ǐ']='i', ['ì']='i',
    ['ō']='o', ['ó']='o', ['ǒ']='o', ['ò']='o', ['ň']='n',
    ['ū']='u', ['ú']='u', ['ǔ']='u', ['ù']='u', ['ǹ']='n',
    ['ǖ']='ü', ['ǘ']='ü', ['ǚ']='ü', ['ǜ']='ü', ['ń']='n',
}

-- **辅助码角标映射表**
local superscript_map = {
    a = "ª", b = "ᵇ", c = "ᶜ", d = "ᵈ", e = "ᵉ", f = "ᶠ", g = "ᵍ",
    h = "ʰ", i = "ⁱ", j = "ʲ", k = "ᵏ", l = "ˡ", m = "ᵐ", n = "ⁿ",
    o = "ᵒ", p = "ᵖ", q = "𐞥", r = "ʳ", s = "ˢ", t = "ᵗ", u = "ᵘ",
    v = "ᵛ", w = "ʷ", x = "ˣ", y = "ʸ", z = "ᶻ",
    ["/"] = "⸝", [" "] = " "
}

local function remove_pinyin_tone(s)
    -- 当前表的所有键都是双字节字符，gsub 对未命中的字符保留原文。
    return (s:gsub("[\194-\223][\128-\191]", tone_map))
end

-- ----------------------
-- # 辅助码拆分提示模块
-- PRO 专用
-- ----------------------
local CF = {}
function CF.init(env)
    if zamo.is_pro_scheme(env) then -- pro 版直接初始化
        CF.get_dict(env)
    end
end

function CF.fini(env)
    env.chaifen_dict = nil
    env.chaifen_cache = nil
    env.chaifen_queue = nil
    env.chaifen_head = nil
end

function CF.get_dict(env)
    if env.chaifen_dict == nil then
        env.chaifen_dict = ReverseLookup("zamo_chaifen")
        env.chaifen_cache = {}
        env.chaifen_queue = {}
        env.chaifen_head = 1
    end
    return env.chaifen_dict
end

function CF.get_comment(cand, env)
    local dict = CF.get_dict(env)
    if not dict then return "" end

    local text = cand.text
    local raw = env.chaifen_cache[text]
    if raw == nil then
        raw = dict:lookup(text)
        local queue = env.chaifen_queue
        if #queue < 1024 then
            queue[#queue + 1] = text
        else
            env.chaifen_cache[queue[env.chaifen_head]] = nil
            queue[env.chaifen_head] = text
            env.chaifen_head = env.chaifen_head % 1024 + 1
        end
        env.chaifen_cache[text] = raw and raw ~= "" and raw or false
    end
    if not raw or raw == "" then return "" end

    local settings = env.settings
    if settings.chaifen_left then
        return settings.chaifen_left .. raw .. settings.chaifen_right
    end

    return raw
end

-- ----------------------
-- # 错音错字提示模块
-- ----------------------
local CR = {}
function CR.init(env)
    env.corrections_cache = nil
    if not env.settings.corrector_enabled then return end
    local auto_delimiter = env.settings.auto_delimiter
    local is_pro = zamo.is_pro_scheme(env)
    -- 根据方案选择加载路径
    local path = (is_pro and "dicts/cuoyin.pro.dict.yaml") or "dicts/cuoyin.dict.yaml"
    local file, close_file, err = zamo.load_file_with_fallback(path)
    if not file then
        log.error(string.format("[super_comment]: 加载失败 %s，错误: %s", path, err))
        return
    end
    local corrections_cache = {}
    env.corrections_cache = corrections_cache
    for line in file:lines() do
        if not line:match("^#") then
            local text, code, weight, comment = line:match("^(.-)\t(.-)\t(.-)\t(.-)$")
            if text and code then
                text = text:match("^%s*(.-)%s*$")
                code = code:match("^%s*(.-)%s*$")
                comment = comment and comment:match("^%s*(.-)%s*$") or ""
                comment = comment:gsub("%s+", auto_delimiter)
                code = code:gsub("%s+", auto_delimiter)
                corrections_cache[code] = { text = text, comment = comment }
            end
        end
    end
    close_file()
end

function CR.get_comment(cand, env)
    local corrections_cache = env.corrections_cache
    local correction = corrections_cache and corrections_cache[cand.comment] or nil
    if not (correction and cand.text == correction.text) then
        return nil
    end
    -- 只认占位符 `comment`，按"刀法"切分
    local left, right = env.settings.corrector_left, env.settings.corrector_right

    if left then
        return left .. correction.comment .. right
    else
        return correction.comment
    end
end

-- ----------------------
-- 部件组字返回的注释unicode
-- ----------------------
local function get_charset_label(text)
    if not text or text == "" then return nil end
    local cp = utf8.codepoint(text)
    if not cp then return nil end

    if cp >= 0x4E00   and cp <= 0x9FFF  then return "基本" end
    if cp >= 0x3400   and cp <= 0x4DBF  then return "扩A" end
    if cp >= 0x20000  and cp <= 0x2A6DF then return "扩B" end
    if cp >= 0x2A700  and cp <= 0x2B73F then return "扩C" end
    if cp >= 0x2B740  and cp <= 0x2B81F then return "扩D" end
    if cp >= 0x2B820  and cp <= 0x2CEAF then return "扩E" end
    if cp >= 0x2CEB0  and cp <= 0x2EBEF then return "扩F" end
    if cp >= 0x2EBF0  and cp <= 0x2EE5F then return "扩I" end
    if cp >= 0x30000  and cp <= 0x3134F then return "扩G" end
    if cp >= 0x31350  and cp <= 0x323AF then return "扩H" end
    if cp >= 0xF900   and cp <= 0xFAFF  then return "兼容" end
    if cp >= 0x2F800  and cp <= 0x2FA1F then return "兼容" end
    return nil
end


local function get_az_comment(cand, env, initial_comment)
    local inner_parts = {}

    if initial_comment and initial_comment ~= "" then
        local segments = {}
        for segment in initial_comment:gmatch("[^%s]+") do
            table.insert(segments, segment)
        end
        local semicolon_count = select(2, (segments[1] or ""):gsub(";", ""))
        local pinyins = {}
        local fuzhu = nil
        for _, segment in ipairs(segments) do
            local pinyin = segment:match("^[^;~]+")
            local fz = nil
            if semicolon_count == 1 then
                fz = segment:match(";(.+)$")
            end
            if pinyin then table.insert(pinyins, pinyin) end
            if not fuzhu and fz and fz ~= "" then fuzhu = fz end
        end

        if #pinyins > 0 then
            local pinyin_str = table.concat(pinyins, ",")
            table.insert(inner_parts, string.format("音%s", pinyin_str))
            if fuzhu then
                table.insert(inner_parts, string.format("辅%s", fuzhu))
            end
        end
    end

    if cand and cand.text then
        local label = get_charset_label(cand.text)
        if label then
            table.insert(inner_parts, label)
        end
    end

    if #inner_parts == 0 then
        return "〔无〕"
    end
    return "〔" .. table.concat(inner_parts, "・") .. "〕"
end


-- ----------------------
-- # 辅助码提示或带调全拼注释模块 (Fuzhu)
-- ----------------------
local function get_fz_comment(settings, initial_comment, use_tone)
    local auto_delimiter = settings.auto_delimiter or " "
    local first_segment = initial_comment:match(settings.fz_segment_pattern) or ""
    -- 无辅助码时直接返回，避免创建段落数组及二次遍历。
    if not first_segment:find(";", 1, true) then
        return initial_comment:gsub(auto_delimiter, " ")
    end

    local fuzhu_comments = {}
    local extract_pattern = use_tone and "^(.-);" or ";(.+)$"
    for segment in initial_comment:gmatch(settings.fz_segment_pattern) do
        local value = segment:match(extract_pattern)
        if value and value ~= "" then
            fuzhu_comments[#fuzhu_comments + 1] = value
        end
    end
    return table.concat(fuzhu_comments, use_tone and " " or "/")
end

local SV = {}

-- 工具：取光标前的编码（安全处理 caret 越界）
local function front_input(ctx, input)
    if not ctx then return "" end
    local raw_full = input or ctx.input or ""
    local caret    = ctx.caret_pos or #raw_full
    if caret < 0 then
        caret = 0
    elseif caret > #raw_full then
        caret = #raw_full
    end
    if caret == #raw_full then return raw_full end
    return raw_full:sub(1, caret)
end

-- 这个模块主要用于将滤镜阶段未修改前的注释或者 preedit
-- 存到上下文变量里，按键处理阶段使用；update_notifier 保证一致性
function SV.init(env)
    env._sv_seq_sig          = ""
    env._sv_last_pre         = ""   -- 最近一次要写入的 preedit
    env._saved_input_for_seq = ""   -- 上次对应的 raw_in（光标前编码）

    local ctx = env.engine.context

    env._sv_ctx_conn = ctx.update_notifier:connect(function(c)
        local raw_in = front_input(c)

        local pre = env._sv_last_pre or ""
        if pre == "" or raw_in == "" then
            return
        end

        -- 不重写：光标前编码 + preedit
        local sig = raw_in .. "\t" .. pre
        if env._sv_seq_sig == sig then
            return
        end

        c:set_property("sequence_preedit_key", raw_in)
        c:set_property("sequence_preedit_val", pre)
        env._sv_seq_sig = sig
    end)
end

-- 断开 notifier，清理状态
function SV.fini(env)
    if env._sv_ctx_conn then
        env._sv_ctx_conn:disconnect()
        env._sv_ctx_conn = nil
    end
    env._sv_seq_sig          = nil
    env._sv_last_pre         = nil
    env._saved_input_for_seq = nil
end

-- 限制更新范围：同一个 raw_in 只记第一次的 preedit
function SV.update_preedit(env, preedit, raw_in)
    preedit = preedit or ""

    if raw_in == "" or preedit == "" then
        return
    end

    if env._saved_input_for_seq ~= raw_in then
        env._saved_input_for_seq = raw_in
        env._sv_last_pre         = preedit
    end
end

-- ----------------------
-- # preedit 数字转上标 & force_upper_aux 双大写辅助码隐藏
-- 整合自文件2的 apply_tone_preedit 函数
-- ----------------------
local function apply_tone_preedit(env, cand, original)
    if not original:find("[A-Z%d]") or cand.text:match("^[%a%p%s]+$") then
        return original
    end
    -- 2. 加载配置
    local aux_symbol = env.settings.aux_symbol

    local preedit = original
    if aux_symbol and aux_symbol ~= "" and preedit:find("[A-Z][A-Z]") then
        -- 3. 核心逻辑：排除前两位是大写的情况，只转换后续出现的双大写
        -- ([A-Z][A-Z]+) 匹配后续连续的两个及以上的大写字母
        local converted = preedit:gsub("^(..?-?)([A-Z][A-Z]+)", function(prefix, upper)
            -- 检查前缀是否包含大写字母。如果前缀里有大写，说明可能是英文输入，不转换
            if prefix:match("[A-Z]") then
                return prefix .. upper
            else
                return prefix .. aux_symbol
            end
        end)

        -- 处理非行首（音节中间或靠后）的双大写
        -- 比如 "nihaoWS" -> "nihao·"
        preedit = converted:gsub("([^%s%^])([A-Z][A-Z]+)", function(prev, upper)
            return prev .. aux_symbol
        end)
    end
    -- 4. 数字映射逻辑（上标转换）
    if preedit:find("%d") then
        preedit = preedit:gsub("([^%d%s]+)(%d+)", function(body, digits)
            local mapped = digits:gsub("%d", env.tone_map)
            return body .. mapped
        end)
    end
    return preedit
end

-- ----------------------
-- 主函数：根据优先级处理候选词的注释和preedit
-- ----------------------
local ZH = {}
function ZH.init(env)
    local config = env.engine.schema.config
    local delimiter = config:get_string('speller/delimiter') or " '"
    local auto_delimiter = delimiter:sub(1, 1)
    local manual_delimiter = delimiter:sub(2, 2)
    local corrector_enabled = config:get_bool("super_comment/corrector")
    if corrector_enabled == nil then corrector_enabled = true end
    env.settings = {
        delimiter = delimiter,
        auto_delimiter = auto_delimiter,
        manual_delimiter = manual_delimiter,
        corrector_enabled = corrector_enabled,
        corrector_type = config:get_string("super_comment/corrector_type") or "{comment}",
        chaifen = config:get_string("super_comment/chaifen") or "〔chaifen〕",
        candidate_length = tonumber(config:get_string("super_comment/candidate_length")) or 1,
    }
    -- 固定配置仅在初始化时读取；选项仍在每次过滤时动态读取。
    local settings = env.settings
    settings.quick_code_indicator = config:get_string("moran/quick_code_indicator") or "⚡️"
    settings.pin_indicator = config:get_string("moran/pin/indicator") or "📌"
    settings.visual_delim = config:get_string("speller/visual_delimiter") or " "
    settings.tone_isolate = config:get_bool("speller/tone_isolate")
    settings.aux_symbol = config:get_string("force_upper_aux/symbol")
    settings.is_zamo_pro = (env.engine.schema.schema_id == "zamo_pro")
    settings.chaifen_left, settings.chaifen_right = settings.chaifen:match("^(.-)chaifen(.-)$")
    settings.corrector_left, settings.corrector_right = settings.corrector_type:match("^(.-)comment(.-)$")
    settings.fz_segment_pattern = "[^" .. auto_delimiter .. "]+"
    settings.pinyin_segment_pattern = "[^" .. auto_delimiter .. manual_delimiter .. "]+"
    local delimiters = (auto_delimiter .. manual_delimiter):gsub("(%W)", "%%%1")
    settings.preedit_separator = delimiters ~= "" and ("[" .. delimiters .. "]") or nil
    env.comment_cache = {}
    env.comment_queue = {}
    env.comment_head = 1
    env.tone_map = {}
    for d = 0, 9 do
        local k = tostring(d)
        local v = config:get_string("tone_preedit/" .. k)
        env.tone_map[k] = (v and v ~= "") and v or k
    end
    CR.init(env)
    SV.init(env)
end

function ZH.fini(env)
    -- 清理
    CF.fini(env)
    SV.fini(env)
    env.corrections_cache = nil
    env.tone_map = nil
    env.comment_cache, env.comment_queue, env.comment_head = nil, nil, nil
end

-- 只存字符串、数字和拆分结果，不跨轮保留 Candidate 或 Context。
-- 过长的动态句子不进缓存。相同注释可以共用音节和辅码。
local COMMENT_LIMIT = 512
local MAX_BYTES = 192
local function comment_info(env, raw)
    local info = env.comment_cache[raw]
    if info then return info end
    local settings = env.settings
    local clean = raw:gsub(settings.quick_code_indicator, ''):gsub(settings.pin_indicator, '')
    info = { clean = clean }
    if #raw <= MAX_BYTES then
        local queue, head = env.comment_queue, env.comment_head
        if queue[head] then env.comment_cache[queue[head]] = nil end
        queue[head] = raw
        env.comment_cache[raw] = info
        env.comment_head = head % COMMENT_LIMIT + 1
    end
    return info
end

local function get_pinyins(info, settings)
    if info.pinyins then return info.pinyins end
    local result = {}
    for seg in info.clean:gmatch(settings.pinyin_segment_pattern) do
        local py = seg:match("^[^;]+")
        if py then result[#result + 1] = py:gsub("[%[%]]", "") end
    end
    info.pinyins = result
    return result
end

-- 同一轮内连续的候选通常共用 preedit。把原文、分隔符和后缀只拆一次。
-- slots 记录可替换项，out 的这些位置每次都会覆盖，不能沿用上一候选的音节。
local function split_preedit(raw, settings, superscript)
    local out, slots = {}, {}
    local pos = 1
    while pos <= #raw do
        local sep = settings.preedit_separator and raw:find(settings.preedit_separator, pos)
        local part = raw:sub(pos, sep and sep - 1 or #raw)
        if part ~= "" then
            out[#out + 1] = part
            if not superscript or #part >= 2 then
                local slot = { index = #out, raw = part }
                if superscript then
                    slot.suffix = part:sub(3):gsub(".", superscript_map)
                elseif not settings.is_zamo_pro then
                    if not sep and #part == 1 then
                        slot.initial = true
                        slot.keep = part:lower():find("[scz]") ~= nil
                    elseif settings.tone_isolate then
                        slot.suffix = part:match("[%a]+([^%a]+)")
                    end
                end
                slots[#slots + 1] = slot
            end
        end
        if not sep then break end
        out[#out + 1] = settings.visual_delim
        pos = sep + 1
    end
    return { raw = raw, out = out, slots = slots }
end

local function render_preedit(info, plan, settings, full)
    local pinyins = get_pinyins(info, settings)
    local out, slots = plan.out, plan.slots
    for i = 1, #slots do
        local slot = slots[i]
        local py = pinyins[i]
        local value = slot.raw
        if py then
            if slot.initial then
                local prefix = py:sub(1, 2)
                if not slot.keep and (prefix == "zh" or prefix == "ch" or prefix == "sh") then
                    value = prefix
                end
            else
                value = slot.suffix and py .. slot.suffix or py
            end
        end
        out[slot.index] = value
    end
    local rendered = table.concat(out)
    if full then rendered = remove_pinyin_tone(rendered) end
    return rendered
end

-- 由高到低找最后生效的注释。覆盖已有结果的分支命中时，低优先级查表可以省掉。
local function base_comment(cand, text, info, env, radical, chaifen, hint, tone)
    local clean = info.clean
    if clean:find("~", 1, true) or clean:find("☯", 1, true) then
        return (clean:gsub("~", " "):gsub("☯", " "))
    end
    if radical then return get_az_comment(cand, env, clean) end
    if env.corrections_cache then
        local correction = CR.get_comment(cand, env)
        if correction and correction ~= "" then return correction end
    end
    if chaifen then
        local split = CF.get_comment(cand, env)
        if split and split ~= "" then return split end
    end
    if (hint or tone) and utf8.len(text) <= env.settings.candidate_length then
        local field = tone and "tone" or "aux"
        if not info[field] then info[field] = get_fz_comment(env.settings, clean, tone) end
        return info[field]
    end
    return ""
end

local markers = {
    user_phrase = "", user_table = "", down = "",
    aux = "󰚔", sentence = "󱙻", model = "󱚤",
}

function ZH.func(input, env)
    local settings = env.settings
    local context = env.engine.context
    local code = context.input
    local radical = zamo.is_in_radical_mode(env)
    local skip_comment = zamo.is_function_mode_active(context) or code == ""
    local tone = context:get_option("tone_hint")
    local hint = context:get_option("fuzhu_hint")
    local chaifen = context:get_option("chaifen_switch")
    local full = context:get_option("full_pinyin")
    local superscript = context:get_option("superscript_fuzhu")
    local rewrite = not radical and (superscript or full or context:get_option("tone_display"))
    local mode = (superscript and 2 or 0) + (full and 1 or 0)
    local decorate = not skip_comment and not code:find("%d%d")
    local raw_in = front_input(context, code)
    local save = raw_in ~= "" and env._saved_input_for_seq ~= raw_in
    local plan

    for cand in input:iter() do
        local genuine = cand:get_genuine()
        local original = genuine.preedit or ""
        if save and original ~= "" then
            SV.update_preedit(env, original, raw_in)
            save = false
        end

        local info
        if rewrite or not skip_comment then
            info = comment_info(env, genuine.comment or "")
        end
        local preedit = original
        if rewrite and info.clean ~= "" then
            -- 每条注释只保留最近一种编码和显示模式。开关切换不会串用结果。
            if info.raw_preedit == original and info.mode == mode then
                preedit = info.rendered
            else
                if not plan or plan.raw ~= original then
                    plan = split_preedit(original, settings, superscript)
                end
                preedit = render_preedit(info, plan, settings, full)
                if #original <= MAX_BYTES and #preedit <= MAX_BYTES then
                    info.raw_preedit, info.mode, info.rendered = original, mode, preedit
                end
            end
        end
        if decorate then preedit = apply_tone_preedit(env, genuine, preedit) end
        if preedit ~= original then genuine.preedit = preedit end

        if not skip_comment then
            local text = cand.text
            if text and text ~= "" then
                local kind = cand.type
                local final
                if kind == "pin_tip" then
                    final = "開始加詞" .. settings.pin_indicator
                else
                    final = base_comment(cand, text, info, env, radical, chaifen, hint, tone)
                    local mark = markers[kind]
                    if kind == "fixed" then mark = settings.quick_code_indicator end
                    if kind == "pinned" then mark = settings.pin_indicator end
                    if mark then final = final .. mark end
                end
                if final ~= info.clean then genuine.comment = final end
            end
        end
        yield(genuine)
    end
end
return ZH
