"use strict"
const $ = id => document.getElementById(id)
const escapeText = value => String(value).replace(/[&<>"']/g, x => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
})[x])
const icon = name => `<svg class="icon" aria-hidden="true"><use href="#${name}"/></svg>`
const button = (text, attr, value, selected) =>
  `<button data-${attr}="${escapeText(value)}" ${selected == null ? "" : `aria-pressed="${selected}"`}>${escapeText(text)}</button>`
const empty = message => `<div class="empty">${escapeText(message)}</div>`
const loaded = new Map()
async function unpack(name) {
  if (!window[name]) {
    await new Promise((resolve, reject) => {
      const file = document.createElement("script")
      file.src = name + ".js"
      file.onload = resolve
      file.onerror = () => reject(Error("数据加载失败，请刷新或检查本地数据文件。"))
      document.head.append(file)
    })
  }
  if (!window.DecompressionStream) throw Error("请使用支持解压缩的新版浏览器打开字表。")
  const bytes = Uint8Array.from(atob(window[name]), c => c.charCodeAt(0))
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"))
  const text = await new Response(stream).text()
  window[name] = null
  return text.split("\n")
}
function load(name) {
  if (!loaded.has(name)) loaded.set(name, unpack(name).catch(e => {
    loaded.delete(name)
    throw e
  }))
  return loaded.get(name)
}
let toastTimer
async function copy(text) {
  const toast = document.querySelector(".toast")
  try {
    await navigator.clipboard.writeText(text)
    toast.textContent = "已复制 " + text
  } catch {
    toast.textContent = "请手动复制 " + text
  }
  clearTimeout(toastTimer)
  toast.hidden = false
  toastTimer = setTimeout(() => { toast.hidden = true }, 1900)
}

// A character may be outside the BMP. Always split the first field by code point.
let chars, current, selection = []
const examples = [..."好明想国码丧墨"]
$("examples").innerHTML = "试一试" + examples.map(c => button(c, "char", c)).join("")
function lookup(query) {
  const q = query.trim() || "好"
  const byCode = /^[a-z]{2}$/i.test(q)
  selection = byCode ? [...chars.keys()].filter(c => chars.get(c)[0] === q.toLowerCase())
                     : [...new Set([...q].filter(c => !/\s/u.test(c)))]
  const first = selection.find(c => chars.has(c))
  if (!first) {
    $("choices").innerHTML = ""
    $("drawing").innerHTML = empty("没有匹配的拆分。请输入汉字、词语或两位墨奇码，例如 nz。")
    return
  }
  showChar(first)
}
function showChar(c, index = 0) {
  current = c
  const [aux, start, end, ...sounds] = chars.get(c)
  const sp = sounds[index]?.slice(0, 2)
  const full = sp ? sp + aux : ""
  const options = selection.filter(x => chars.has(x))
  const missed = selection.filter(x => !chars.has(x))
  $("choices").innerHTML = (options.length > 1 ? options.map(x => button(x, "select", x, x === c)).join("") : "") +
    (missed.length ? `<span class="quiet">未收录　${escapeText(missed.join(" "))}</span>` : "")
  function part(root, i) {
    const complex = [...root].length > 1
    return `<div class="info"><div class="root ${complex ? "complex" : ""}"><span>${escapeText(root)}</span></div>
      <div><small>${i ? "末" : "首"}部件</small><b>${aux[i]}</b></div></div>`
  }
  const keycaps = `<kbd class="first">${aux[0]}</kbd><kbd class="last">${aux[1]}</kbd>`
  const entry = escapeText(c)
  $("drawing").innerHTML = `<article class="board">
    <div class="diagram">
      <span class="corner">字形拆解</span>
      <div class="parts">
        <div class="sheet"><span>${entry}</span></div>
        <svg class="branch" viewBox="0 0 60 150" aria-hidden="true">
          <path d="M0 75H16Q29 75 29 62V25Q29 12 42 12H58M16 75Q29 75 29 88V125Q29 138 42 138H58M52 6l6 6-6 6M52 132l6 6-6 6" stroke="currentColor" stroke-width="1.7" fill="none"/>
        </svg>
        <div class="radicals">${part(start, 0)}${part(end, 1)}</div>
      </div>
    </div>
    <div class="details">
      <div class="titleline">
        <div class="reading"><strong>${entry}</strong>${sounds.map((s,i) => button(s.slice(2), "sound", i, i === index)).join("")}</div>
        <button class="textlink" data-code="${entry}">查简码 ${icon("arrow")}</button>
      </div>
      <div class="keyline">
        ${sp ? `<div><kbd>${sp[0]}</kbd><kbd>${sp[1]}</kbd><small>小鹤双拼</small></div><i>+</i>` : ""}
        <div>${keycaps}<small>墨奇辅码</small></div>
        <button class="copy" data-copy="${full || aux}" aria-label="复制 ${full || aux}" title="复制编码">${icon("copy")}</button>
      </div>
      ${sp ? `<div class="routes">
        <span><code>${sp}@${aux}</code>用 @ 看提示，再补辅码</span>
        <span><code>${full}/</code>遇到双拼误切，末尾加 / 再选字</span>
      </div>` : "<p>读音与拆分表未能对应，仅显示字形。</p>"}
      <div class="practice">
        <label for="practice">练一遍</label>
        <input id="practice" placeholder="${full || aux}" autocomplete="off" spellcheck="false" autocapitalize="off" maxlength="12">
        <output for="practice" id="feedback"></output>
      </div>
    </div>
  </article>`
  const target = full || aux
  $("practice").oninput = e => {
    const value = e.target.value.toLowerCase()
    const ok = target.startsWith(value)
    $("feedback").className = ok ? "" : "bad"
    $("feedback").textContent = !value ? "" : value === target ? "正确 ✓" :
      ok ? "下一键 " + target[value.length] : "再试一次"
  }
}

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
  $("topics").innerHTML = lessons.map(([text], i) => button(text, "topic", i, topic === i)).join("")
  $("lesson").innerHTML = `<div class="step">按键演示　${step + 1} / ${frames.length}</div>
    <h2>${escapeText(title)}</h2>
    <div class="demo-keys">${keys.map(key => `<kbd>${escapeText(key)}</kbd>`).join("")}</div>
    <div class="candidates">${items.map((w, i) => `<span class="${picked === i ? "chosen" : ""}"><small>${i+1}</small>${escapeText(w)}</span>`).join("")}</div>
    <p>${escapeText(description)}</p>
    <div class="controls"><button data-prev ${step ? "" : "disabled"}>上一步</button><button data-next>${step + 1 === frames.length ? "再看一遍" : "下一步 →"}</button></div>`
}


// Main scheme, emoji on, clean dictionary. Verified using librime.
const tested = new Map([
  ["cwm", ["错误码", 1]],
  ["vtm", ["状态码", 1]],
  ["sjk", ["数据库", 1]],
  ["fwq", ["服务器", 1]],
  ["jqr", ["机器人", 1]],
  ["urf", ["输入法", 1]],
  ["bmi", ["编程", 1]],
  ["xmi", ["线程", 1]],
  ["vnt", ["智能体", 1]],
  ["wjm", ["文件名", 1]],
  ["ysb", ["压缩包", 1]],
  ["jrx", ["兼容性", 1]],
  ["cdl", ["菜单栏", 1]],
  ["bbh", ["版本号", 1]],
  ["dpj", ["单片机", 1]],
  ["kib", ["课程表", 1]],
  ["byl", ["保研率", 1]],
  ["fltl", ["分类讨论", 1]],
  ["gjl", ["工具链", 2]],
  ["xlh", ["小狼毫", 2]],
  ["gjt", ["工具条", 2]],
  ["cyy", ["C语言", 1]],
  ["dxi", ["多线程", 1]],
  ["uji", ["时间戳", 1]],
  ["sju", ["随机数", 1]],
  ["hdy", ["宏定义", 1]],
  ["pyl", ["偏移量", 1]],
  ["kvm", ["扩展名", 1]],
  ["pvb", ["配置表", 1]],
  ["wjs", ["文件锁", 1]],
  ["jzq", ["加载器", 1]],
  ["kwj", ["库文件", 1]],
  ["gjb", ["工具包", 1]],
  ["glq", ["管理器", 1]],
  ["fwd", ["服务端", 1]],
  ["wqx", ["无权限", 1]],
  ["jgh", ["结构化", 1]],
  ["rly", ["软路由", 1]],
  ["hlw", ["互联网", 1]],
  ["mmx", ["密码学", 1]],
  ["avb", ["安装包", 1]],
  ["xbb", ["新版本", 1]],
  ["cub", ["测试版", 1]],
  ["cbl", ["侧边栏", 1]],
  ["dxx", ["大小写", 1]],
  ["xgi", ["修改成", 1]],
  ["bdh", ["本地化", 1]],
  ["vhi", ["转换成", 1]],
  ["vhq", ["转换器", 1]],
  ["tuc", ["提示词", 1]],
  ["dmx", ["大模型", 1]],
  ["lit", ["流程图", 1]],
  ["nct", ["内存条", 1]],
  ["cik", ["存储卡", 1]],
  ["drq", ["电容器", 1]],
  ["ffk", ["负反馈", 1]],
  ["iux", ["传输线", 1]],
  ["xpz", ["芯片组", 1]],
  ["ldi", ["锂电池", 1]],
  ["kvq", ["控制器", 1]],
  ["idb", ["充电宝", 1]],
  ["xlo", ["向量", 1]],
  ["hzb", ["横坐标", 1]],
  ["zzb", ["纵坐标", 1]],
  ["jzb", ["极坐标", 1]],
  ["jst", ["计算题", 1]],
  ["cut", ["测试题", 1]],
  ["xyw", ["校园网", 1]],
  ["yjs", ["研究所", 1]],
  ["iwx", ["查文献", 1]],
  ["bbu", ["并不是", 1]],
  ["uju", ["实际上", 1]],
  ["jbu", ["基本上", 1]],
  ["bmy", ["并没有", 1]],
  ["bwd", ["不稳定", 1]],
  ["gzl", ["工作量", 1]],
  ["gzr", ["工作日", 1]],
  ["gsw", ["告诉我", 1]],
  ["kdh", ["肯定会", 1]],
  ["yje", ["也就是", 1]],
  ["dxz", ["到现在", 1]],
  ["hix", ["会出现", 1]],
  ["nky", ["你可以", 1]],
  ["vbf", ["这部分", 1]],
  ["jdd", ["简单的", 1]],
  ["dvl", ["到这里", 1]],
  ["rgy", ["如果有", 1]],
  ["bqy", ["标签页", 2]],
  ["guh", ["格式化", 2]],
  ["dmt", ["多模态", 2]],
  ["ujv", ["十进制", 2]],
  ["ujx", ["时间线", 2]],
  ["xxl", ["信息量", 2]],
  ["jld", ["交流电", 2]],
  ["hlu", ["行列式", 2]],
  ["zbx", ["坐标系", 2]],
  ["zbv", ["坐标轴", 2]],
  ["yju", ["研究生", 2]],
  ["xkh", ["小括号", 2]],
  ["ujd", ["时间点", 2]],
  ["xxm", ["新项目", 1]],
  ["vck", ["主仓库", 1]],
  ["cbb", ["此版本", 1]],
  ["fhi", ["符号串", 1]],
  ["iwb", ["纯文本", 1]],
  ["fwu", ["服务商", 1]],
  ["vuk", ["知识库", 1]],
  ["vhw", ["转换为", 1]],
  ["gjh", ["国际化", 1]],
  ["kux", ["可实现", 1]],
  ["dpm", ["大屏幕", 1]],
  ["tyy", ["投影仪", 1]],
  ["tuy", ["提示音", 1]],
  ["jsd", ["加速度", 1]],
  ["xsd", ["相似度", 1]],
  ["xud", ["小数点", 1]],
  ["wjf", ["微积分", 1]],
  ["jsi", ["计算出", 1]],
  ["yth", ["研讨会", 1]],
  ["uqb", ["申请表", 1]],
  ["ysh", ["有时候", 1]],
  ["ybs", ["也不是", 1]],
  ["hxy", ["还需要", 1]],
  ["hmy", ["还没有", 1]],
  ["ygh", ["应该会", 1]],
  ["cky", ["才可以", 1]],
  ["bcz", ["不存在", 1]],
  ["bny", ["不能用", 1]],
  ["grh", ["该如何", 1]],
  ["gvg", ["更直观", 1]],
  ["gwd", ["更稳定", 1]],
  ["ijd", ["常见的", 1]],
  ["xru", ["显然是", 1]],
  ["hmq", ["很明确", 1]],
  ["hfz", ["很复杂", 1]],
  ["gju", ["估计是", 1]],
  ["zij", ["最常见", 1]],
  ["hsj", ["花时间", 1]],
  ["xqi", ["想清楚", 1]],
  ["gzu", ["工作室", 1]],
  ["glc", ["管理层", 1]],
  ["fuz", ["发生在", 1]],
  ["gxl", ["更新了", 2]],
  ["kkd", ["可靠的", 2]],
  ["btd", ["不同的", 2]],
  ["gxy", ["更需要", 2]],
  ["vql", ["准确率", 2]],
  ["gzm", ["该怎么", 2]],
  ["zyy", ["作用域", 2]],
  ["yux", ["要实现", 2]],
  ["yuj", ["右上角", 2]],
  ["jtj", ["据统计", 2]],
  ["ujn", ["时间内", 2]],
  ["bju", ["不就是", 2]],
  ["jqxx", ["机器学习", 2]],
  ["udxx", ["深度学习", 2]],
  ["xxdu", ["线性代数", 2]],
  ["jkwd", ["接口文档", 2]],
  ["kxjf", ["科学计数法", 2]],
  ["sh", ["丧", 1]],
  ["sht", ["死胡同", 1]],
  ["hc", ["好", 1]],
  ["hcn", ["好彩年", 1]],
  ["dyjj", ["东一句西一句", 1]],
])


const fallback = new Map([
  ["fwq", ["狒", "fwqf/"]],
  ["jqr", ["僦", "jqry/"]],
  ["urf", ["拴", "urfw/"]],
  ["bmi", ["蝙", "bmic/"]],
  ["xmi", ["蚬", "xmij/"]],
  ["wjm", ["椀", "wjmv/"]],
  ["ysb", ["痈", "ysby/"]],
  ["jrx", ["鄄", "jrxe/"]],
  ["cyy", ["皴", "cyyp/"]],
  ["uji", ["蟮", "ujik/"]],
  ["sju", ["馓", "sjuw/"]],
  ["hdy", ["醢", "hdym/"]],
  ["kvm", ["櫆", "kvmd/"]],
  ["wjs", ["绾", "wjsl/"]],
  ["gjb", ["疳", "gjbg/"]],
  ["glq", ["犷", "glqg/"]],
  ["fwd", ["沸", "fwdf/"]],
  ["hlw", ["璜", "hlwb/"]],
  ["mmx", ["愐", "mmxm/"]],
  ["bdh", ["稗", "bdhu/"]],
  ["vhi", ["蟑", "vhiu/"]],
  ["vhq", ["獐", "vhqu/"]],
  ["tuc", ["荼", "tucm/"]],
  ["dmx", ["惦", "dmxv/"]],
  ["lit", ["坜", "litl/"]],
  ["nct", ["垴", "nctx/"]],
  ["cik", ["呲", "cikb/"]],
  ["ffk", ["吩", "ffkf/"]],
  ["iux", ["怵", "iuxu/"]],
  ["xpz", ["邂", "xpzn/"]],
  ["idb", ["瘥", "idbg/"]],
  ["hzb", ["瘊", "hzbu/"]],
  ["jst", ["坰", "jstk/"]],
  ["xyw", ["珣", "xywo/"]],
  ["yjs", ["罨", "yjsd/"]],
  ["bbu", ["豳", "bbuu/"]],
  ["uju", ["嶦", "ujuk/"]],
  ["jbu", ["馑", "jbuw/"]],
  ["bmy", ["鳊", "bmyc/"]],
  ["bwd", ["𬇙", "bwdb/"]],
  ["gzl", ["耇", "gzlj/"]],
  ["gzr", ["佝", "gzrj/"]],
  ["gsw", ["珙", "gswg/"]],
  ["kdh", ["炌", "kdhj/"]],
  ["xxm", ["柙", "xxmj/"]],
  ["vck", ["啁", "vckk/"]],
  ["fhi", ["蚄", "fhif/"]],
  ["vuk", ["嘱", "vuky/"]],
  ["vhw", ["璋", "vhwu/"]],
  ["gjh", ["秆", "gjhg/"]],
  ["kux", ["喾", "kuxk/"]],
  ["dpm", ["楪", "dpmm/"]],
  ["tyy", ["鲀", "tyyt/"]],
  ["tuy", ["酴", "tuym/"]],
  ["jsd", ["泂", "jsdk/"]],
  ["xsd", ["夐", "xsdw/"]],
  ["xud", ["溆", "xudy/"]],
  ["wjf", ["挽", "wjfe/"]],
  ["yth", ["爚", "ythc/"]],
  ["ysh", ["㶲", "yshy/"]],
  ["ybs", ["𬘡", "ybsy/"]],
  ["bcz", ["孢", "bczb/"]],
  ["bny", ["鳔", "bnyu/"]],
  ["grh", ["爟", "grhv/"]],
  ["gvg", ["庋", "gvgv/"]],
  ["ijd", ["浐", "ijdi/"]],
  ["xru", ["碹", "xrud/"]],
  ["gju", ["矸", "gjug/"]],
  ["zij", ["镃", "zijy/"]],
  ["hsj", ["𫟹", "hsjg/"]],
  ["xqi", ["䗛", "xqio/"]],
  ["gzu", ["岣", "gzuj/"]],
  ["fuz", ["跗", "fuzc/"]],
])

// Search the fixed table. Only a tested route gets an actual selection key.
let rows, filter = "featured", page = 0, matches = [], term = "", debounce
const pageSize = 18
const filters = [["featured","常用"],["all","全部"],["1","一码"],["2","二码"],["3","三码"],["4","四码"],["5","五码"]]
$("quick").innerHTML = "常查" + ["数据库","工具链","相似度","jqxx"].map(x => button(x,"code",x)).join("")
function keymap() {
  const keys = new Map(rows.slice(0, 26).map(([k, words]) => [k, words[0]]))
  return ["qwertyuiop","asdfghjkl","zxcvbnm"].map(row =>
    `<div class="maprow">${[...row].map(k => `<button data-code="${k}">${k}<b>${escapeText(keys.get(k))}</b></button>`).join("")}</div>`
  ).join("")
}
function search() {
  if (!rows) return
  clearTimeout(debounce)
  page = 0
  term = $("keyword").value.trim().toLowerCase()
  if (term && filter === "featured") filter = "all"
  $("filters").innerHTML = filters.map(([v,t]) => button(t,"filter",v,filter === v)).join("")
  $("keymap").innerHTML = !term && (filter === "1" || filter === "featured") ? keymap() : ""
  const exact = [], prefix = [], other = []
  const codeQuery = /^[a-z]/.test(term)
  for (const row of rows) {
    const [k, words, plain] = row
    if (filter === "featured" ? !tested.has(k) : filter !== "all" && Number(filter) !== k.length) continue
    if (!term) {
      exact.push(row)
    } else if (k === term || words.some(x => x.toLowerCase() === term)) {
      exact.push(row)
    } else if ((codeQuery && k.startsWith(term)) || plain.startsWith(term) || plain.includes("\t" + term)) {
      prefix.push(row)
    } else if (plain.includes(term)) {
      other.push(row)
    }
  }
  if (filter === "featured") {
    const order = new Map([...tested.keys()].map((k,i) => [k,i]))
    exact.sort((a,b) => order.get(a[0]) - order.get(b[0]))
  }
  matches = exact.concat(prefix,other)
  display()
}
function display() {
  const max = Math.ceil(matches.length/pageSize)
  const count = matches.length.toLocaleString("zh-CN")
  const start = page * pageSize
  const title = filter === "featured" ? "常用示例" : "匹配结果"
  const results = matches.slice(start, start+pageSize).map(([k, words]) => {
    const proof = tested.get(k)
    const alt = fallback.get(k)
    const list = words.map(word => {
      const hit = (term && word.toLowerCase().includes(term)) || (!term && proof?.[0] === word)
      return `<button class="word${hit ? " hit" : ""}" data-char="${escapeText(word)}" title="查看拆字">${escapeText(word)}</button>`
    }).join("")
    const selected = proof ? `${escapeText(proof[0])} <kbd>${proof[1] === 1 ? "空格" : ";"}</kbd>` : "—"
    return `<tr><td><button data-copy="${escapeText(k)}" title="复制编码"><code>${escapeText(k)}</code>${icon("copy")}</button></td>
      <td>${list}</td><td>${selected}${alt ? `<small class="alt">${alt[0]} <code>${alt[1]}</code> 空格</small>` : ""}</td></tr>`
  }).join("")
  $("results").innerHTML = results ? `<div class="tools"><strong>${title} · ${count} 组</strong><span>点编码复制，点字词看拆法</span></div>
    <div class="table"><table><thead><tr><th>编码</th><th>固定表顺序</th><th>实测上屏</th></tr></thead>
    <tbody>${results}</tbody></table></div>` : empty("当前范围没有匹配项。请换一个字词、编码或筛选条件。")
  $("paging").innerHTML = max > 1 ?
    `<button data-page="-1" ${!page ? "disabled" : ""}>上一页</button>${page+1} / ${max}<button data-page="1" ${page+1 >= max ? "disabled" : ""}>下一页</button>` : ""
}
let routeVersion = 0
async function route() {
  const version = ++routeVersion
  const view = ["tips", "codes"].includes(location.hash.slice(1)) ? location.hash.slice(1) : "split"
  document.querySelectorAll("main > section").forEach(el => { el.hidden = el.id !== view })
  for (const link of document.querySelectorAll("nav a")) {
    if (link.hash === "#" + view) {
      link.setAttribute("aria-current","page")
      document.title = link.textContent + " · 雑䁿"
    } else link.removeAttribute("aria-current")
  }
  window.scrollTo(0,0)
  if (view === "tips") return showLesson()
  try {
    if (view === "split") {
      if (!chars) {
        const data = await load("characters")
        chars = new Map(data.map(line => {
          const [head, ...values] = line.split("\t")
          return [[...head][0], [head.slice(-2), ...values]]
        }))
      }
      if (version === routeVersion) lookup($("character").value)
    } else {
      if (!rows) {
        $("results").innerHTML = empty("正在加载固定字词表…")
        const data = await load("shortcuts")
        rows = data.map(line => {
          const [key, ...words] = line.split("\t")
          return [key, words, words.join("\t").toLowerCase()]
        })
      }
      if (version === routeVersion) search()
    }
  } catch (error) {
    $(view === "split" ? "drawing" : "results").innerHTML = empty(error.message)
  }
}
function go(view) {
  if (location.hash === "#" + view || (!location.hash && view === "split")) route()
  else location.hash = view
}
document.addEventListener("click", e => {
  const btn = e.target.closest("button")
  if (!btn) return
  const data = btn.dataset
  if ("char" in data) {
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
    page += Number(data.page)
    display()
    $("results").scrollIntoView({block:"start"})
  } else if ("topic" in data || "prev" in data || "next" in data) {
    if ("topic" in data) { topic = Number(data.topic); step = 0 }
    else step = "prev" in data ? Math.max(0,step-1) : (step+1)%lessons[topic][2].length
    showLesson()
    $("topics").children[topic].scrollIntoView({block:"nearest",inline:"nearest"})
  }
})
$("splitForm").onsubmit = e => { e.preventDefault(); if (chars) lookup($("character").value) }
$("character").onsearch = () => { if (chars) lookup($("character").value) }
$("codeForm").onsubmit = e => { e.preventDefault(); search() }
$("keyword").oninput = e => {
  clearTimeout(debounce)
  if (!e.isComposing) debounce = setTimeout(search, 140)
}
window.addEventListener("hashchange",route)
route()
