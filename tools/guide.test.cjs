// Run with node --test tools/guide.test.cjs. No browser or packages needed.
const {test} = require("node:test")
const assert = require("node:assert/strict")
const {readFileSync} = require("node:fs")
const {join} = require("node:path")
const {gunzipSync, gzipSync} = require("node:zlib")
const createLookup = require("../docs/lookup.js")

function generated(name) {
  const script = readFileSync(join(__dirname, "../docs", name + ".js"), "utf8")
  return JSON.parse(script.slice(script.indexOf(" = ") + 3))
}
const data = generated("preview")
const chars = generated("characters"), codes = generated("shortcuts")
const decode = encoded => gunzipSync(Buffer.from(encoded, "base64")).toString().split("\n")
const lines = decode(codes)
const keys = new Map(lines.map(line => [line.split("\t", 1)[0], line]))

test("preview stays small and reproduces full dictionary entries", () => {
  assert.ok(Buffer.byteLength(JSON.stringify(data)) < 24 * 1024)
  assert.equal(data.total, lines.reduce((n, line) => n + line.split("\t").length - 1, 0))
  assert.deepEqual(data.singles, lines.filter(line => line.indexOf("\t") === 1))
  assert.deepEqual(data.featured, Object.keys(data.verified).map(key => keys.get(key)))
  for (const [key, [word, , alt]] of Object.entries(data.verified)) {
    const words = keys.get(key).split("\t").slice(1)
    assert.ok(words.includes(word))
    if (alt) assert.ok(words.includes(alt))
  }
})

test("every part has a matching example and every printed key works without loading a table", () => {
  const byChar = new Map()
  const pairs = new Set()
  for (const line of decode(chars)) {
    const [head, a, b] = line.split("\t")
    const [c, x, y] = [...head]
    byChar.set(c, line)
    pairs.add(x+a)
    pairs.add(y+b)
  }
  const seed = new Set(data.chars)
  for (const c of data.examples) assert.ok(seed.has(byChar.get(c)))
  assert.equal(Object.keys(data.parts).length, 26)
  for (const [key, parts] of Object.entries(data.parts)) {
    assert.ok(seed.has(byChar.get(parts[0][1])))
    for (const [part, c] of parts) {
      const [head, a, b] = byChar.get(c).split("\t")
      assert.ok((head.endsWith(key) && b === part) || (head.at(-2) === key && a === part))
      assert.ok(pairs.delete(key + part))
    }
  }
  assert.equal(pairs.size, 0)
})

test("reverse lookup preserves all characters, supplementary code points and source order", async () => {
  const lookup = createLookup(), name = "characters"
  const groups = new Map()
  for (const line of decode(chars)) {
    const key = line.split("\t", 1)[0].slice(-2)
    if (!groups.has(key)) groups.set(key, [])
    groups.get(key).push(line)
  }
  const query = "好𬇙好?"
  const words = await lookup({name, query, encoded:chars})
  assert.deepEqual(words.map(s => [...s][0]), ["好","𬇙"])
  for (const [key, group] of groups) {
    assert.deepEqual(await lookup({name, query:key.toUpperCase()}), group)
  }
})

test("shortcut search matches original exact, prefix and substring ranking and pagination", async () => {
  const lookup = createLookup()
  const request = {name:"shortcuts", scope:"all", offset:0, limit:18}
  await lookup({...request, query:"", encoded:codes})
  for (const scope of ["all","1","2","3","4","5"]) {
    const rows = lines.filter(line => scope === "all" || line.indexOf("\t") === Number(scope))
    const page = await lookup({...request, query:"", scope, offset:18})
    assert.deepEqual(page, {count:rows.length, lines:rows.slice(18,36)})
    for (const query of ["fwq","数据库","狒","用","c语言","jqxx","h","a","m","i","nauio","uy/","𬇙","<span>"]) {
      const exact = [], prefix = [], rest = []
      for (const line of rows) {
        const [code, ...words] = line.toLowerCase().split("\t")
        if (code === query || words.includes(query)) exact.push(line)
        else if (code.startsWith(query) || words.some(w => w.startsWith(query))) prefix.push(line)
        else if (words.some(w => w.includes(query))) rest.push(line)
      }
      const expected = exact.concat(prefix, rest)
      for (const offset of [0,18]) {
        const result = await lookup({...request, query, scope, offset})
        assert.deepEqual(result, {count:expected.length, lines:expected.slice(offset, offset+18)})
      }
    }
  }
})

test("a failed decode can be retried without a page reload", async () => {
  const lookup = createLookup()
  const request = {name:"characters", query:"好"}
  await assert.rejects(lookup({...request, encoded:"AAAA"}))
  const encoded = gzipSync("好nz\t女\t子\thchǎo").toString("base64")
  assert.equal((await lookup({...request, encoded})).length, 1)
})

test("web guide markup and styles preserve core accessibility guardrails", () => {
  const html = readFileSync(join(__dirname, "../docs/index.html"), "utf8")
  const css = readFileSync(join(__dirname, "../docs/style.css"), "utf8")
  const app = readFileSync(join(__dirname, "../docs/app.js"), "utf8")

  // Skip link points to #main landmark.
  assert.match(html, /<a\b[^>]*class="skip-link"[^>]*href="#main"/)
  assert.match(html, /<main\b[^>]*id="main"/)

  // Every <div> with aria-label also declares a role.
  for (const match of html.matchAll(/<div\b[^>]*aria-label="[^"]*"[^>]*>/g)) {
    assert.match(match[0], /\brole="group"/, `missing role="group" on ${match[0]}`)
  }

  // Status toast remains mounted in DOM (no hidden attribute) for screen-reader live updates.
  assert.match(html, /<div\b[^>]*class="toast"[^>]*role="status"[^>]*>/)
  assert.doesNotMatch(html, /<div\b[^>]*class="toast"[^>]*\bhidden\b/)
  assert.doesNotMatch(app, /toast\.hidden\s*=/)

  // Inputs do not suppress focus outlines with outline: none.
  assert.doesNotMatch(css, /(?:form|practice)\s+input[^{]*\{[^}]*outline:\s*none/)

  // Theme switch hit target is at least 24x24 CSS px.
  const themeRule = css.match(/#theme\s*\{([^}]*)\}/)
  assert.ok(themeRule, "missing #theme rule")
  const height = Number(themeRule[1].match(/height:\s*(\d+)px/)?.[1])
  const width = Number(themeRule[1].match(/width:\s*(\d+)px/)?.[1])
  assert.ok(height >= 24 && width >= 24, `expected #theme >= 24x24, got ${width}x${height}`)
})
