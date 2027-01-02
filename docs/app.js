"use strict"
const $ = id => document.getElementById(id)
const escapeText = value => String(value).replace(/[&<>"']/g, x => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
})[x])
const icon = name => `<svg class="icon" aria-hidden="true"><use href="#${name}"/></svg>`
const button = (text, attr, value, selected, label) =>
  `<button data-${attr}="${escapeText(value)}"${selected == null ? "" : ` aria-pressed="${selected}"`}${label ? ` aria-label="${escapeText(label)}"` : ""}>${escapeText(text)}</button>`
const empty = message => `<div class="empty">${escapeText(message)}</div>`
function syncTheme() {
  const dark = document.documentElement.dataset.theme === "dark"
  $("theme").setAttribute("aria-checked", String(dark))
  $("theme").title = dark ? "切换至浅色模式" : "切换至深色模式"
  $("theme").innerHTML = `<span>${icon(dark ? "moon" : "sun")}</span>`
}
$("theme").onclick = () => {
  const value = $("theme").getAttribute("aria-checked") === "true" ? "light" : "dark"
  document.documentElement.dataset.theme = value
  try { localStorage.setItem("zamo.theme", value) } catch {}
  syncTheme()
}
matchMedia("(prefers-color-scheme: dark)").addEventListener("change", e => {
  try { if (localStorage.getItem("zamo.theme")) return } catch {}
  document.documentElement.dataset.theme = e.matches ? "dark" : "light"
  syncTheme()
})
syncTheme()

function focusQuery() {
  if ($("tips").hidden) {
    const input = $("codes").hidden ? $("character") : $("keyword")
    input.focus({preventScroll:true})
    input.select()
    window.scrollTo(0,0)
  } else {
    location.hash = "split"
    window.addEventListener("hashchange", focusQuery, {once:true})
  }
}
$("find").onclick = focusQuery
document.querySelector(".skip-link")?.addEventListener("click", e => {
  e.preventDefault()
  const main = $("main")
  main.focus()
  main.scrollIntoView({block: "start"})
})
if (/Mac|iPhone|iPad/.test(navigator.platform)) $("find").querySelector("kbd").textContent = "⌘ K"
document.addEventListener("keydown", e => {
  if ((e.ctrlKey || e.metaKey) && !e.altKey && !e.isComposing && e.key.toLowerCase() === "k") {
    e.preventDefault()
    focusQuery()
  }
})

function runWorker() {
  const lookup = createLookup()
  self.onmessage = async ({data}) => {
    const {id} = data
    try { self.postMessage({id, result: await lookup(data)}) }
    catch (error) { self.postMessage({id, error: error.message}) }
  }
}

const loaded = new Map()
function loadData(name, fileName = name) {
  if (window[name]) return Promise.resolve()
  if (!loaded.has(name)) {
    const file = document.createElement("script")
    file.src = fileName + ".js" + (["preview", "shortcuts"].includes(fileName) ? "?v=3" : "")
    loaded.set(name, new Promise((resolve, reject) => {
      file.onload = () => window[name] ? resolve() : reject(Error("字表内容不完整。"))
      file.onerror = () => reject(Error("字表加载失败，请检查网络或本地文件。"))
      document.head.append(file)
    }).catch(error => {
      loaded.delete(name)
      throw error
    }).finally(() => file.remove()))
  }
  return loaded.get(name)
}
let worker, localLookup, requestId = 0
const pending = new Map()
function startWorker() {
  let url
  try {
    url = URL.createObjectURL(new Blob([createLookup.toString(), "\n(", runWorker.toString(), ")()"], {type:"text/javascript"}))
    worker = new Worker(url)
    worker.onmessage = ({data}) => {
      const job = pending.get(data.id)
      pending.delete(data.id)
      if (data.error) job.reject(Error(data.error))
      else job.resolve(data.result)
    }
    worker.onerror = () => {
      worker.terminate()
      worker = null
      localLookup = createLookup()
      for (const job of pending.values()) job.resolve(localLookup(job.request))
      pending.clear()
    }
  } catch {
    localLookup = createLookup()
  } finally {
    if (url) URL.revokeObjectURL(url)
  }
}
async function queryTable(name, options) {
  await Promise.all([loadData("createLookup", "lookup"), loadData(name)])
  if (!worker && !localLookup) startWorker()
  const request = {id: ++requestId, name, ...options}
  if (window[name]) {
    request.encoded = window[name]
    window[name] = null
    loaded.set(name, Promise.resolve())
  }
  try {
    if (localLookup) return await localLookup(request)
    return await new Promise((resolve, reject) => {
      pending.set(request.id, {resolve, reject, request})
      worker.postMessage(request)
    })
  } catch (error) {
    pending.delete(request.id)
    loaded.delete(name)
    throw error
  }
}

let toastTimer, toastFrame
async function copy(text) {
  const toast = document.querySelector(".toast")
  let message
  try {
    await navigator.clipboard.writeText(text)
    message = "已复制 " + text
  } catch {
    message = "请手动复制 " + text
  }
  clearTimeout(toastTimer)
  cancelAnimationFrame(toastFrame)
  toast.textContent = ""
  toast.classList.add("visible")
  toastFrame = requestAnimationFrame(() => { toast.textContent = message })
  toastTimer = setTimeout(() => {
    toast.classList.remove("visible")
    toast.textContent = ""
  }, 1900)
}

// Split the first field by code point, including characters outside the BMP.
function parseChars(lines) {
  return new Map(lines.map(line => {
    const [head, ...values] = line.split("\t")
    return [String.fromCodePoint(head.codePointAt(0)), [head.slice(-2), ...values]]
  }))
}
let seed, tested, singles
let chars, current, selection = [], choicePage = 0, splitVersion = 0
const choiceSize = 24
function setupPreview() {
  if (seed) return
  seed = parseChars(guidePreview.chars)
  tested = new Map(Object.entries(guidePreview.verified))
  singles = new Map(guidePreview.singles.map(line => line.split("\t").slice(0, 2)))
  $("total").textContent = guidePreview.total.toLocaleString("zh-CN")
  $("examples").innerHTML = "<span>例字</span>" + [...guidePreview.examples].map(c => button(c, "char", c, null, `查看例字 ${c}`)).join("")
  $("quick").innerHTML = "<span>示例</span>" + ["数据库","工具链","相似度","jqxx"].map(x => button(x,"code",x,null,`查询示例 ${x}`)).join("")
}
let splitTimer
async function lookup(query) {
  clearTimeout(splitTimer)
  const version = ++splitVersion
  const q = query.trim() || "好"
  const byCode = /^[a-z]{2}$/i.test(q)
  const wanted = [...new Set([...q].filter(c => !/\s/u.test(c)))]
  let result = seed
  $("drawing").removeAttribute("aria-busy")
  if (byCode || !wanted.every(c => seed.has(c))) {
    $("drawing").setAttribute("aria-busy", "true")
    $("choices").innerHTML = ""
    $("drawing").innerHTML = empty("正在查询拆字表…")
    try {
      const lines = await queryTable("characters", {query:q})
      if (version !== splitVersion) return
      result = parseChars(lines)
    } catch (error) {
      if (version === splitVersion) $("drawing").innerHTML = empty(error.message) + retry("split")
      return
    } finally {
      if (version === splitVersion) $("drawing").removeAttribute("aria-busy")
    }
  }
  chars = result
  selection = byCode ? [...chars.keys()] : wanted
  choicePage = 0
  const first = selection.find(c => chars.has(c))
  if (!first) {
    for (const key of $("partKeys").querySelectorAll(".related")) key.classList.remove("related")
    $("choices").innerHTML = ""
    $("drawing").innerHTML = empty("没有匹配的拆分。请输入汉字、词语或两位墨奇码，例如 nz。")
    return
  }
  showChar(first)
}
function showChoices() {
  const options = selection.filter(x => chars.has(x))
  const missed = selection.filter(x => !chars.has(x))
  const pages = Math.ceil(options.length / choiceSize)
  const start = choicePage * choiceSize
  const items = options.slice(start, start + choiceSize)
  $("choices").innerHTML = (options.length > 1 ? items.map(x => button(x, "select", x, x === current, `选择汉字 ${x}`)).join("") : "") +
    (pages > 1 ? '<div class="more-choices"><button data-choice="-1" ' + (choicePage ? "" : "disabled") +
      '>上一组</button> ' + (choicePage+1) + ' / ' + pages + ' <button data-choice="1" ' +
      (choicePage+1 === pages ? "disabled" : "") + '>下一组</button></div>' : "") +
    (missed.length ? '<span class="quiet">未收录　' + missed.length + ' 个字符</span>' : "")
}

const keyboardRows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
function keyboard(makeKey) {
  return keyboardRows.map(row => '<div class="maprow">' + [...row].map(makeKey).join("") + '</div>').join("")
}
let partKey = "n"
function showParts(key, expanded = false) {
  partKey = key
  for (const btn of $("partKeys").querySelectorAll("button")) {
    btn.setAttribute("aria-pressed", String(btn.dataset.part === key))
  }
  const list = guidePreview.parts[key]
  const count = expanded ? list.length : 4
  $("partLabel").textContent = key.toUpperCase() + " 键 · " + list.length + " 个部件"
  $("partSamples").innerHTML = list.slice(0, count).map(([part, c]) =>
    '<button data-char="' + escapeText(c) + '" aria-label="部件 ' + escapeText(part) + '，查看例字 ' + c +
    '"><span>' + escapeText(part) + '</span>' + icon("arrow") + '<b>' + c + '</b></button>'
  ).join("")
  $("expandParts").hidden = list.length <= 4
  $("expandParts").textContent = expanded ? "收起" : "展开全部"
  $("expandParts").setAttribute("aria-expanded", String(expanded))
}
function setupParts() {
  if ($("partKeys").childElementCount) return
  $("partKeys").innerHTML = keyboard(key => {
    const part = escapeText(guidePreview.parts[key][0][0])
    return '<button data-part="' + key + '" aria-label="' + key + ' 键，' + part + '">' + key + '<b>' + part + '</b></button>'
  })
  showParts(partKey)
}

function showChar(c, index = 0) {
  current = c
  const [aux, start, end, ...sounds] = chars.get(c)
  const sp = sounds[index]?.slice(0, 2)
  const full = sp ? sp + aux : ""
  showChoices()
  if (!aux.includes(partKey)) showParts(aux[0])
  for (const btn of $("partKeys").querySelectorAll("button")) {
    btn.classList.toggle("related", aux.includes(btn.dataset.part))
  }
  function part(root, i) {
    return `<button class="radical" data-part="${aux[i]}" aria-label="${i ? '末' : '首'}部件 ${escapeText(root)}，查看 ${aux[i]} 键">
      <span>${escapeText(root)}</span><code>${aux[i]}</code></button>`
  }
  const entry = escapeText(c)
  const target = full || aux
  $("drawing").innerHTML = `<article class="board">
    <div class="character">
      <div class="sheet"><span>${entry}</span></div>
      <div class="reading">${sounds.map((s,i) => button(s.slice(2), "sound", i, i === index, `切换读音 ${s.slice(2)}`)).join("")}</div>
    </div>
    <div class="details">
      <div class="fact primary"><span>${sp ? "全码" : "辅码"}</span>
        <button class="copy" data-copy="${target}" aria-label="复制 ${target}" title="复制编码"><code>${target}</code>${icon("copy")}</button>
        <button class="textlink" data-code="${entry}" aria-label="查简码：${entry}">查简码 ${icon("arrow")}</button>
      </div>
      ${sp ? `<div class="fact"><span>小鹤双拼</span><code>${sp}</code></div>` : ""}
      <div class="fact"><span>墨奇拆分</span><div class="roots">${part(start, 0)}<i>+</i>${part(end, 1)}</div></div>
    </div>
    <div class="practice">
      <label for="practice">试打练习</label>
      <input id="practice" placeholder="${target}" autocomplete="off" spellcheck="false" autocapitalize="off" maxlength="12" aria-describedby="feedback">
      <output for="practice" id="feedback">输入完整编码试试</output>
    </div>
  </article>
  ${sp ? `<div class="routes">
    <span><code>${sp}@${aux}</code>查看辅码提示</span>
    <span><code>${full}/</code>避免双拼误切</span>
  </div>` : '<p class="quiet">读音与拆分表未能对应，仅显示字形。</p>'}`
  $("practice").oninput = e => {
    const value = e.target.value.toLowerCase()
    const ok = target.startsWith(value)
    $("feedback").className = !ok ? "bad" : value === target ? "good" : ""
    $("feedback").textContent = !value ? "输入完整编码试试" : value === target ? "正确 ✓" :
      ok ? "下一键 " + target[value.length] : "再试一次"
  }
}

const compactTopics = ["出简让全", "选词", "声调", "四码词", "英文造词"]
const lessons = [
  ["出简让全", "给同音词留个位置", [
    [["hc"], ["好","👌","🙆‍♂️","🙆‍♀️","何曾","缓存"], 0, "只打双拼 hc 就能选「好」。输入法里的闪电标记表示固定字词。"],
    [["hcn"], ["好彩年","好","👌"], 1, "加一位辅码后，「好彩年」排在前面。用分号仍能选「好」。"],
    [["hcnz","/"], ["好","👌","🙆‍♂️","🙆‍♀️"], 0, "四个字母可能被当成两个音节。补上斜杠，首选回到「好」。"]
  ]],
  ["选词与表情", "分号和左 Shift 有什么区别？", [
    [["gjl",";"], ["赣","工具链","攻击力","工具栏"], 1, "赣保留首选。按分号选「工具链」。"],
    [["jqr","左 Shift"], ["机器人","🤖","僦","倃"], 2, "表情打开时，🤖 占第二位。左 Shift 直接取第三项「僦」。"],
    [["hc",";"], ["好","👌","🙆‍♂️","🙆‍♀️","何曾","缓存"], 4, "分号从第二项开始找可用候选，这里会跳过连续的表情，选中「何曾」。"]
  ]],
  ["辅码和声调", "从同音字里找出「好」", [
    [["hc","@","nz"], ["好","👌","🙆‍♂️","🙆‍♀️","号","豪"], 0, "先输入 hc，按 @ 显示辅码提示。再补女 n、子 z，缩小范围。"],
    [["hc","9","nz"], ["好","👌","🙆‍♂️","🙆‍♀️","郝"], 0, "7、8、9、0 依次表示一至四声。想打 hǎo 时，先用 9 指定三声。"]
  ]],
  ["四码选词", "让双拼和长词共用四键", [
    [["jqxx",";"], ["救下","机器学习","就下","揪下"], 1, "保留双拼首选「救下」，分号选「机器学习」。"],
    [["xxdu",";"], ["下肚","线性代数","下毒","下渡"], 1, "同样的打法也能选「线性代数」。在简码速查里搜索长词，可以看到已验证的按键。"],
    [["fltl","空格"], ["分类讨论","法律条例"], 0, "分类讨论已经调为首选，用空格上屏即可。"]
  ]],
  ["英文造词", "用斜杠分词，保留空格", [
    [["hello","/","world","``"], ["hello world","Hello World","HELLO WORLD"], 0, "输入 hello/world 后连按两次反引号，选择需要的大小写形式。"],
    [["hello","/","world","``","2"], ["hello world","Hello World","HELLO WORLD"], 1, "按 2 选首字母大写的写法。实际在输入法中选词会写入英文用户词库。"]
  ]]
]
let topic = 0, step = 0
function showLesson() {
  const [, title, frames] = lessons[topic]
  const [keys, items, picked, description] = frames[step]
  $("topics").innerHTML = lessons.map(([text], i) =>
    `<button data-topic="${i}" aria-pressed="${topic === i}" aria-label="${text}"><span>${text}</span><span>${compactTopics[i]}</span></button>`
  ).join("")
  $("lesson").innerHTML = `<div class="step">按键演示　${step + 1} / ${frames.length}</div>
    <h2>${escapeText(title)}</h2>
    <div class="demo-keys">${keys.map(key => `<kbd>${escapeText(key)}</kbd>`).join("")}</div>
    <div class="candidates">${items.map((w, i) => `<span class="${picked === i ? "chosen" : ""}"><small>${i+1}</small>${escapeText(w)}</span>`).join("")}</div>
    <p>${escapeText(description)}</p>
    <div class="controls"><button data-prev ${step ? "" : "disabled"}>上一步</button><button data-next>${step + 1 === frames.length ? "再看一遍" : "下一步 →"}</button></div>`
}


// Only a verified route gets an actual selection key.
const retry = view => '<button class="retry solid" data-retry="' + view + '">重新加载</button>'
let filter = "featured", page = 0, term = "", debounce, searchVersion = 0
const pageSize = 18
const filters = [["featured","常用"],["all","全部"],["1","一码"],["2","二码"],["3","三码"],["4","四码"],["5","五码"]]
function keymap() {
  return keyboard(k => {
    const word = escapeText(singles.get(k))
    return `<button data-code="${k}" aria-label="${k} 键，一码字 ${word}">${k}<b>${word}</b></button>`
  })
}
async function search(nextPage = 0, scroll = false) {
  clearTimeout(debounce)
  const version = ++searchVersion
  term = $("keyword").value.trim().toLowerCase()
  if (term && filter === "featured") filter = "all"
  $("filters").innerHTML = filters.map(([v,t]) => button(t,"filter",v,filter === v)).join("")
  $("keymap").innerHTML = !term && (filter === "1" || filter === "featured") ? keymap() : ""
  const offset = nextPage * pageSize
  const preview = !term && (filter === "featured" ? guidePreview.featured : filter === "1" ? guidePreview.singles : null)
  if (preview) {
    page = nextPage
    display(preview.slice(offset, offset + pageSize), preview.length)
    if (scroll) $("results").scrollIntoView({block:"start"})
    return
  }
  $("results").setAttribute("aria-busy", "true")
  $("paging").innerHTML = ""
  // A cold network request can take seconds. Show verified hits right away,
  // and label the preview until the complete, ranked page arrives.
  const loading = setTimeout(() => {
    if (version !== searchVersion) return
    const quick = term ? [...guidePreview.singles, ...guidePreview.featured].filter(line => {
      const fields = line.toLowerCase().split("\t")
      return (filter === "all" || fields[0].length === Number(filter)) && fields.includes(term)
    }) : []
    if (quick.length) display(quick.slice(0, pageSize), quick.length, true)
    else $("results").innerHTML = empty("正在查询固定字词表…")
  }, 80)
  try {
    const result = await queryTable("shortcuts", {query:term, scope:filter, offset, limit:pageSize})
    if (version !== searchVersion) return
    page = nextPage
    display(result.lines, result.count)
    if (scroll) {
      $("results").scrollIntoView({block:"start"})
    }
  } catch (error) {
    if (version !== searchVersion) return
    $("results").removeAttribute("aria-busy")
    $("results").innerHTML = empty(error.message) + retry("codes")
  } finally {
    clearTimeout(loading)
  }
}
function display(lines, total, partial = false) {
  if (!partial) $("results").removeAttribute("aria-busy")
  const max = Math.ceil(total/pageSize)
  const count = total.toLocaleString("zh-CN")
  const title = partial ? "常用预览，正在查询全表" : filter === "featured" ? "常用示例" : "匹配结果"
  const results = lines.map(line => {
    const [k, ...words] = line.split("\t")
    const proof = tested.get(k)
    const alt = proof?.[2] ? proof.slice(2) : null
    const list = words.map(word => {
      const hit = (term && word.toLowerCase().includes(term)) || (!term && proof?.[0] === word)
      return `<button class="word${hit ? " hit" : ""}" data-char="${escapeText(word)}" aria-label="${escapeText(word)}，查看拆字" title="查看拆字">${escapeText(word)}</button>`
    }).join("")
    const selected = proof ? `${escapeText(proof[0])} <kbd>${proof[1] === 1 ? "空格" : ";"}</kbd>` : "—"
    return `<tr><td><button data-copy="${escapeText(k)}" aria-label="复制编码 ${escapeText(k)}" title="复制编码"><code>${escapeText(k)}</code>${icon("copy")}</button></td>
      <td>${list}</td><td>${selected}${alt ? `<small class="alt">${escapeText(alt[0])} <code>${escapeText(alt[1])}</code> 空格</small>` : ""}</td></tr>`
  }).join("")
  $("results").innerHTML = results ? `<div class="tools"><strong>${title} · ${count} 组</strong><span>点编码复制，点字词看拆法</span></div>
    <div class="table"><table><thead><tr><th>编码</th><th>固定表顺序</th><th>实测上屏</th></tr></thead>
    <tbody>${results}</tbody></table></div>` : empty("当前范围没有匹配项。请换一个字词、编码或筛选条件。")
  $("paging").innerHTML = !partial && max > 1 ?
    `<button data-page="-1" ${!page ? "disabled" : ""}>上一页</button>${page+1} / ${max}<button data-page="1" ${page+1 >= max ? "disabled" : ""}>下一页</button>` : ""
}
let navigation = 0
async function route() {
  const version = ++navigation
  clearTimeout(debounce)
  clearTimeout(splitTimer)
  ++splitVersion
  ++searchVersion
  $("results").removeAttribute("aria-busy")
  const view = ["tips", "codes"].includes(location.hash.slice(1)) ? location.hash.slice(1) : "split"
  document.querySelectorAll("main > section").forEach(el => { el.hidden = el.id !== view })
  for (const link of document.querySelectorAll("nav a")) {
    if (link.hash === "#" + view) {
      link.setAttribute("aria-current","page")
      document.title = link.textContent + " · 雑䁿"
    } else link.removeAttribute("aria-current")
  }
  if (version > 1) window.scrollTo(0,0)
  if (view === "tips") return showLesson()
  if (!seed) {
    try {
      await loadData("guidePreview", "preview")
      if (version !== navigation) return
      setupPreview()
    } catch (error) {
      if (version !== navigation) return
      $("drawing").removeAttribute("aria-busy")
      $(view === "split" ? "drawing" : "results").innerHTML = empty(error.message) + retry(view)
      return
    }
  }
  if (view === "split") {
    setupParts()
    lookup($("character").value)
  } else search()
}
function go(view) {
  if (location.hash === "#" + view || (!location.hash && view === "split")) route()
  else location.hash = view
}
document.addEventListener("click", e => {
  const btn = e.target.closest("button")
  if (!btn) return
  const data = btn.dataset
  if ("retry" in data) go(data.retry)
  else if ("part" in data) {
    showParts(data.part)
    if (btn.classList.contains("radical")) {
      $("partKeys").querySelector(`[data-part="${data.part}"]`).focus({preventScroll:true})
      $("partSamples").scrollIntoView({block:"nearest"})
    }
  } else if (btn.id === "expandParts") showParts(partKey, btn.getAttribute("aria-expanded") !== "true")
  else if ("choice" in data) {
    choicePage += Number(data.choice)
    showChar(selection.filter(x => chars.has(x))[choicePage * choiceSize])
  } else if ("char" in data) {
    $("character").value = data.char
    go("split")
  } else if ("code" in data) {
    $("keyword").value = data.code
    filter = "all"
    go("codes")
  } else if ("select" in data) showChar(data.select)
  else if ("sound" in data) showChar(current, Number(data.sound))
  else if ("copy" in data) copy(data.copy)
  else if ("filter" in data) {
    filter = data.filter
    if (filter === "featured") $("keyword").value = ""
    search()
  } else if ("page" in data) {
    search(page + Number(data.page), true)
  } else if ("topic" in data || "prev" in data || "next" in data) {
    if ("topic" in data) { topic = Number(data.topic); step = 0 }
    else step = "prev" in data ? Math.max(0,step-1) : (step+1)%lessons[topic][2].length
    showLesson()
    if ("topic" in data) $("topics").children[topic].focus({preventScroll:true})
    else $("lesson").querySelector("button[data-" + ("prev" in data && step ? "prev" : "next") + "]").focus({preventScroll:true})
  }
})
// Ignore intermediate IME compositions and supersede stale worker responses.
function bindSearch(form, input, run, cancel) {
  function schedule(e) {
    cancel()
    if (seed && !e.isComposing) run(false)
  }
  $(input).addEventListener("input", schedule)
  $(input).addEventListener("compositionend", schedule)
  $(form).onsubmit = e => {
    e.preventDefault()
    cancel()
    if (seed) run(true)
  }
}
bindSearch("splitForm", "character", immediate => {
  const query = $("character").value
  if (immediate || !query) lookup(query)
  else splitTimer = setTimeout(() => lookup(query), 120)
}, () => { clearTimeout(splitTimer); ++splitVersion })
bindSearch("codeForm", "keyword", immediate => {
  if (immediate) search()
  else debounce = setTimeout(search, 90)
}, () => { clearTimeout(debounce); ++searchVersion })
window.addEventListener("hashchange",route)
route()
