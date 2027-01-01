---@dependency zrmdb.txt

local Module = {}

---A more robust io.open
---Search the user data dir, then the shared data dir, then well-known
---system dirs. Errors are only logged when the file is found nowhere.
---@param rel_path string a relative path
function Module.open_rime_file(rel_path, pathsep)
    local dirs = { rime_api.get_user_data_dir() }
    if rime_api.get_shared_data_dir then
        table.insert(dirs, rime_api.get_shared_data_dir())
    end
    if pathsep ~= '\\' then
        table.insert(dirs, '/usr/local/share/rime-data')
        table.insert(dirs, '/usr/share/rime-data')
    end

    local errors = {}
    for _, dir in ipairs(dirs) do
        local path = dir .. pathsep .. rel_path
        local file, err = io.open(path)
        if file then
            return file
        end
        table.insert(errors, 'moran: failed to open ' .. path .. ', error: ' .. tostring(err))
    end
    for _, msg in ipairs(errors) do
        log.error(msg)
    end
    return nil
end

local function freeze_aux_table(codes, max_cp)
    -- string.pack and string.unpack are only available on Lua 5.3+.
    -- If they are not supported, just don't freeze the table.
    if string.pack == nil or string.unpack == nil then
        return codes
    end
    local offsets, values = {}, {}
    local pos = 1
    for cp = 0, max_cp + 1 do
        offsets[cp + 1] = string.pack("<I4", pos)
        local value = codes[cp]
        if value then
            values[#values + 1] = value
            pos = pos + #value
        end
    end
    local index, data = table.concat(offsets), table.concat(values)
    return setmetatable({}, {
        __index = function(_, cp)
            if type(cp) ~= "number" or cp < 0 or cp > max_cp or cp % 1 ~= 0 then return nil end
            local first, after = string.unpack("<I4I4", index, cp * 4 + 1)
            if first < after then return data:sub(first, after - 1) end
        end})
end

---Load zrmdb.txt bundled with the standard Moran distribution.
---@return table<integer,string>?
function Module.load_zrmdb()
    if Module.aux_table then
        return Module.aux_table
    end
    local pathsep = (package.config or '/'):sub(1, 1)
    local file = Module.open_rime_file('lua' .. pathsep .. 'zrmdb.txt', pathsep)
    if not file then
        log.error('failed to open auxfile!')
        return nil
    end
    local aux_table = {}
    local max_cp = 0
    for line in file:lines() do
        local key, value = line:match("^(.+)\t(.+)$")
        key = key and utf8.codepoint(key)
        if key and value then
            aux_table[key] = " " .. value
            if key > max_cp then max_cp = key end
        end
    end
    file:close()
    -- freeze_aux_table could be inlined, but that way produces more
    -- memory garbage.
    Module.aux_table = freeze_aux_table(aux_table, max_cp)

    -- Let the host reclaim the temporary buffers.
    return Module.aux_table
end

function Module.iter_translation(xlation)
    local nxt, thisobj = xlation:iter()
    return function()
        local cand = nxt(thisobj)
        if cand == nil then
            return nil
        end
        return cand
    end
end

-- |Returns a stateful iterator of Candidates.
--
-- 'transform' can be optionally provided to do post-process.
function Module.query_translation(translator, input, seg, transform)
    local xlation = translator:query(input, seg)
    if xlation == nil then
        return function() return nil end
    end
    local nxt, thisobj = xlation:iter()
    return function()
        local cand = nxt(thisobj)
        if cand == nil then
            return nil
        end
        if transform == nil then
            return cand
        else
            return transform(cand)
        end
    end
end

---Check if a Unicode codepoint is a Chinese character. Up to Unicode 17.
---@param codepoint integer
---@return boolean
function Module.unicode_code_point_is_chinese(codepoint)
    return (codepoint >= 0x4E00 and codepoint <= 0x9FFF)   -- basic
        or (codepoint >= 0x3400 and codepoint <= 0x4DBF)    -- ext a
        or (codepoint >= 0x20000 and codepoint <= 0x2A6DF)  -- ext b
        or (codepoint >= 0x2A700 and codepoint <= 0x2B73F)  -- ext c
        or (codepoint >= 0x2B740 and codepoint <= 0x2B81F)  -- ext d
        or (codepoint >= 0x2B820 and codepoint <= 0x2CEAF)  -- ext e
        or (codepoint >= 0x2CEB0 and codepoint <= 0x2EBE0)  -- ext f
        or (codepoint >= 0x30000 and codepoint <= 0x3134A)  -- ext g
        or (codepoint >= 0x31350 and codepoint <= 0x323AF)  -- ext h
        or (codepoint >= 0x2EBF0 and codepoint <= 0x2EE5F)  -- ext i
        or (codepoint >= 0x323B0 and codepoint <= 0x3347f)  -- ext j
end

---Get a stateful iterator of each unicode codepoint in a string
---@param word string
---@return function():number?
function Module.codepoints(word)
    local f, s, i = utf8.codes(word)
    local value = nil
    return function()
        i, value = f(s, i)
        if i then
            return i, value
        else
            return nil
        end
    end
end

---Return true if @str is purely Chinese.
---@param str str
---@return boolean
function Module.str_is_chinese(str)
    for _, cp in Module.codepoints(str) do
        if not Module.unicode_code_point_is_chinese(cp) then
            return false
        end
    end
    return true
end

---Yield all candidates in an iterator.
---@param iter function():Candidate a stateful iterator
function Module.yield_all(iter)
    for c in iter do
        yield(c)
    end
end

---Make a function-based stateful iterator peekable.
---Returns a callable object that has two methods 'peek' and 'next'.
---Calling the object is equivalent to call 'next' on it.
function Module.make_peekable(f)
    local it = {
        peeked = false,
        peek_val = nil,
    }
    function it:peek()
        if self.peeked then
            return self.peek_val
        else
            self.peek_val = f()
            self.peeked = true
            return self.peek_val
        end
    end

    function it:next()
        return it()
    end

    local mt = {
        __call = function(self)
            if self.peeked then
                self.peeked = false
                local ret = self.peek_val
                self.peek_val = nil
                return ret
            else
                return f()
            end
        end
    }
    setmetatable(it, mt)
    return it
end

---Get a bool-typed config value with default value.
---Due to nil and false both being falsy, 'or' shouldn't be used.
function Module.get_config_bool(env, key, deflt)
    local val = env.engine.schema.config:get_bool(key)
    if val == nil then
        return deflt
    end
    return val
end

function Module.segment_is_reverse_lookup(seg)
    -- return seg:has_tag("reverse_tiger")
    --    or seg:has_tag("reverse_zrlf")
    --    or seg:has_tag("reverse_cangjie5")
    --    or seg:has_tag("reverse_stroke")
    --    or seg:has_tag("reverse_tick")
    if seg:has_tag("kagiroi") then
        return true
     end

    -- 所有反查都不過濾：
    for tag, _ in pairs(seg.tags) do
        if tag:match("^reverse_") then
            return true
        end
    end
    return false
end

function Module.is_reverse_lookup(env)
    local seg = env.engine.context.composition:back()
    if not seg then
        return false
    end
    return Module.segment_is_reverse_lookup(seg)
end

function Module.Thunk(functor)
    local result = nil
    return function()
        if result == nil then
            result = functor()
        end
        return result
    end
end

return Module

-- Local Variables:
-- lua-indent-level: 4
-- End:
