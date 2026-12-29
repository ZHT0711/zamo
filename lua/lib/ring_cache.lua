-- Bounded FIFO ring-buffer cache helper.
-- Zero external dependencies; compatible with Lua 5.1 through Lua 5.4 and LuaJIT.
local ring_cache = {}

---Create a new bounded FIFO ring cache.
---@param limit integer
---@return table
function ring_cache.new(limit)
    return {
        values = {},
        queue = {},
        head = 1,
        limit = limit,
    }
end

---Insert or overwrite a key in the cache, evicting the oldest key when full.
---Overwriting an existing key updates cache.values[key] without advancing cache.head.
---@param cache table
---@param key any
---@param value any
function ring_cache.put(cache, key, value)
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

---Reset cache entries and FIFO queue state while preserving cache.limit.
---@param cache table
function ring_cache.clear(cache)
    cache.values = {}
    cache.queue = {}
    cache.head = 1
end

return ring_cache
