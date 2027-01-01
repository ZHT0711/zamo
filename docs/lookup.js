"use strict"

// This function also runs in a blob worker so docs/index.html works via file://.
function createLookup() {
  const indexes = new Map()
  async function unpack(encoded) {
    if (typeof DecompressionStream === "undefined") throw Error("请使用支持解压缩的新版浏览器打开字表。")
    let bytes
    if (Uint8Array.fromBase64) bytes = Uint8Array.fromBase64(encoded)
    else {
      const binary = atob(encoded)
      bytes = new Uint8Array(binary.length)
      for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i)
    }
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"))
    return (await new Response(stream).text()).split("\n")
  }
  function characterIndex(lines) {
    const byChar = new Map(), byCode = new Map()
    for (const line of lines) {
      const char = String.fromCodePoint(line.codePointAt(0))
      const code = line.slice(char.length, char.length + 2)
      byChar.set(char, line)
      if (!byCode.has(code)) byCode.set(code, [])
      byCode.get(code).push(line)
    }
    return ({query}) => /^[a-z]{2}$/i.test(query)
      ? byCode.get(query.toLowerCase()) || []
      : [...new Set(query)].map(c => byChar.get(c)).filter(Boolean)
  }
  function shortcutIndex(lines) {
    // Keep one string per group. Split only the rows that will actually be drawn.
    const folded = lines.map(line => line.toLowerCase())
    const ranges = new Map()
    for (let i = 0; i < lines.length; i++) {
      const n = String(lines[i].indexOf("\t"))
      if (!ranges.has(n)) ranges.set(n, [i, i])
      ranges.get(n)[1] = i + 1
    }
    let lastTerm, lastScope, matches
    return ({query, scope, offset, limit}) => {
      const [from, to] = scope === "all" ? [0, lines.length] : ranges.get(scope) || [0, 0]
      if (!query) return {count: to - from, lines: lines.slice(from + offset, Math.min(to, from + offset + limit))}
      if (query !== lastTerm || scope !== lastScope) {
        const exact = [], prefix = [], other = []
        const codeQuery = /^[a-z]/.test(query)
        const wordStart = "\t" + query, whole = wordStart + "\t", code = query + "\t"
        for (let i = from; i < to; i++) {
          const line = folded[i]
          if (!line.includes(query)) continue
          if (line.startsWith(code) || line.endsWith(wordStart) || line.includes(whole)) exact.push(i)
          else if ((codeQuery && line.startsWith(query)) || line.includes(wordStart)) prefix.push(i)
          else if (line.includes(query, line.indexOf("\t") + 1)) other.push(i)
        }
        matches = exact.concat(prefix, other)
        lastTerm = query
        lastScope = scope
      }
      return {count: matches.length, lines: matches.slice(offset, offset + limit).map(i => lines[i])}
    }
  }
  return async request => {
    const {name, encoded} = request
    if (!indexes.has(name)) {
      const build = name === "characters" ? characterIndex : shortcutIndex
      indexes.set(name, unpack(encoded).then(build).catch(error => {
        indexes.delete(name)
        throw error
      }))
    }
    return (await indexes.get(name))(request)
  }
}

if (typeof module !== "undefined") module.exports = createLookup
