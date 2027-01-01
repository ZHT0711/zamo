local moran = require("moran")
local ring_cache = require("lib/ring_cache")
-- 2026-10-17: 非汉字先放行，字符缓存逐项 FIFO 淘汰。
local Top = {}

local MEMO = ring_cache.new(3000)

local kNoExclude = 0
local kCharTrad = 1 -- t | f
local kCharSimp = 2 -- t | j
local kCharBoth = 3 -- t | f | j
local kCharExtended = 4

function Top.init(env)
   env.charset = ReverseLookup("moran_charset")
   env.memo = MEMO.values
   env.memo_cap = MEMO.limit

   local charset = env.engine.schema.config:get_string("moran/charset") or "both"
   if charset == "simp" then
      env.exclude_charset = kCharTrad
   elseif charset == "trad" then
      env.exclude_charset = kCharSimp
   else
      env.exclude_charset = kNoExclude
   end
end

function Top.fini(env)
   env.charset = nil
   env.memo = nil
end

function Top.tags_match(seg, env)
   return env.charset ~= nil and not env.engine.context:get_option("extended_charset")
      and not seg:has_tag("unicode") and not moran.segment_is_reverse_lookup(seg)
end

function Top.func(t_input, env)
   -- 根據選項計算用戶需要的字集（cs）
   for cand in t_input:iter() do
      if Top.InCharset(env, cand.text, env.exclude_charset) then
         yield(cand)
         -- log.error("passed " .. cand.text)
      else
         -- log.error("filtered " .. cand.text)
      end
   end
end

-- For each Chinese char in text, if it is not in charset, return false.
function Top.InCharset(env, text, filter_cs)
   for i, codepoint in moran.codepoints(text) do
      local char_cs = Top.CodepointInCharset(env, codepoint)
      if char_cs == kCharExtended -- Only show it in Unrestricted mode
         or char_cs == filter_cs  -- Should be filtered
      then
         return false
      end
   end
   return true
end

function Top.CodepointInCharset(env, codepoint)
   if env.memo[codepoint] ~= nil then
      return env.memo[codepoint]
   end
   if not moran.unicode_code_point_is_chinese(codepoint) then
      return kCharBoth
   end
   local res = env.charset:lookup(utf8.char(codepoint))
   if res == nil or res == '' then
      res = kCharExtended
   elseif res == 't' then
      res = kCharBoth
   elseif res == 'f' then
      res = kCharTrad
   elseif res == 'j' then
      res = kCharSimp
   end
   ring_cache.put(MEMO, codepoint, res)
   return res
end

return Top

-- Local Variables:
-- lua-indent-level: 4
-- End:
