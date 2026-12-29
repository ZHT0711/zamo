---@dependency zrmdb.txt

local Module = {}

---A more robust io.open
---@param rel_path string a relative path
function Module.open_rime_file(rel_path, pathsep)
    -- Case 1: user dir
    local path = rime_api.get_user_data_dir() .. pathsep .. rel_path
    local file, err = io.open(path)
    if file then
        return file
    else
        log.error('moran: failed to open ' .. path .. ', error: ' .. err)
    end

    -- Case 2: shared dir
    if pathsep == '\\' then
        return nil
    end
    local prefixes = {
        '/usr/local/share/rime-data/',
        '/usr/share/rime-data/'
    }
    for _, prefix in pairs(prefixes) do
        path = prefix .. rel_path
        file, err = io.open(path)
        if file then
            return file
        else
            log.error('moran: failed to open ' .. path .. ', error: ' .. err)
        end
    end
    return nil
end

---Load zrmdb.txt bundled with the standard Moran distribution.
---@return table<integer,table<string>>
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
    for line in file:lines() do
        local key, value = line:match("^(.+)\t(.+)$")
        key = utf8.codepoint(key)
        if key and value then
            aux_table[key] = " " .. value
        end
    end
    file:close()
    Module.aux_table = aux_table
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
