# 雑䁿随手查

[墨奇拆字](https://zht0711.github.io/zamo/#split) · [输入技巧](https://zht0711.github.io/zamo/#tips) · [简码速查](https://zht0711.github.io/zamo/#codes)

页面只读取仓库内的静态文件，查询和练习留在当前浏览器。用近期版本的 Chrome、Edge、Safari 或 Firefox 打开 `docs/index.html` 即可使用。打开拆字页或简码页时，只读取例字、键位、一码和常用简码预览。直接打开「输入技巧」也无需预览文件。查其他汉字、用两位辅码反查或检索完整简码表时，浏览器才加载对应压缩字表。「常用预览」只展示已收录的精确匹配，查询结束后以完整结果为准。

按 Ctrl + K（macOS 用 ⌘ + K）可聚焦查询框。页面跟随系统明暗设置，也可在右上角切换。浏览器仅保存手动选择的主题。

部件键盘上每键标一个代表部件。点键可展开该键全部部件，点部件旁的例字查看首末取码。同一部件可在不同字形中出现，键位按拆分表实际记录归组。按两位辅码反查时，每组最多展示 24 个字。

页面通过 Web Worker 在后台解压和检索。浏览器禁用 Worker 时使用主线程。解压使用浏览器的 `DecompressionStream` 解压，无第三方脚本、远程字体或后台查询。

## 数据与署名

- 拆字依照 [zamo_chaifen.dict.yaml](../zamo_chaifen.dict.yaml) 的首末部件和墨奇编码，读音取自 [万象单字词库](../dicts/zi.pro.dict.yaml)。依照 [小鹤双拼规则](../zamo_algebra.yaml) 生成双拼。多音字优先展示字频较高的读音，读音与辅码未能匹配时保留字形。复合部件沿用原表的减笔和组合记号。感谢 [墨奇音形](https://github.com/gaboolic/moqiyinxing.github.io) 与 [万象词库](https://github.com/amzxyz/rime-wanxiang-data)。
- 简码来自 [魔然固定字词表的本仓库版本](../moran_fixed_simp.dict.yaml)。原作者为吕奉先、SunShine、小幽幽、ksqsf、sky、Kuroame。保留 [CC BY-SA 4.0+](https://creativecommons.org/licenses/by-sa/4.0/) 许可，改动包括简体增补、权重调整、按编码分组和压缩。感谢 [魔然](https://moran.rimeinn.org/zh-Hans/) 与 [雜然](https://github.com/LightGuOne/zaran)。
- 「实测上屏」取自开启表情、空白用户词库的雑䁿主方案。164 个示例中，154 个为这两轮调频，另有 5 个四码分号选词和 5 个保留首选的例子。另列出 73 个让位单字的完整辅码打法。演示列出部分首页候选。页面不模拟 Rime 实时组句、学习、个人置顶或不同方案的排序。

## 公开词表

私人词条请保存在本机用户词库，避免把日用词表直接复制到仓库。压缩文件和离线页面都能还原词表内容。

生成前、提交前和 CI 会核对公开固定表的多字词集合。新增或删除多字词时，先在本机审阅差异，确认可公开后再更新 `tools/guide.py` 的 `PUBLIC_WORDS`。摘要使用去重后的多字词，按 Unicode 码点升序排列，以 LF 连接，末尾不加换行，再对 UTF-8 字节取 SHA-256。仅调整权重或编码无需改摘要。运行 `python -X utf8 tools/guide.py --check` 可只读核对简码快照。检查只能发现集合变化，仍需人工判断词条是否适合公开。

## 更新页面

在仓库根目录使用 Python 3.10 以上版本运行下列命令。第二条同时生成一个便携 HTML，保留在仓库外。

```sh
python -X utf8 tools/guide.py
python -X utf8 tools/guide.py --offline ../zamo-guide.html
```

修改拆分、读音或固定词表后，重新生成 docs 下的 characters.js、shortcuts.js 和 preview.js。词库自动同步与网页快照分别维护。实测示例保存在 [verified.tsv](verified.tsv)，第三列的 1 表示空格，2 表示分号，末两列可记录让位单字和完整打法。调整简码或选词规则时，需要用主方案重新测试相关按键。生成器只检查字词是否仍在对应编码下。

使用 Node.js 20 或更新版本运行以下测试，检查预览体积、所有键位及例字、反查顺序、简码搜索和出错重试。

~~~sh
node --test tools/guide.test.cjs
~~~

只将网页文件放在 `docs/` 下，安装配方无需打包本页。
