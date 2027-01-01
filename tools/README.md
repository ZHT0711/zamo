# 雑䁿随手查

[墨奇拆字](https://zht0711.github.io/zamo/#split) · [方案小巧思](https://zht0711.github.io/zamo/#tips) · [简码速查](https://zht0711.github.io/zamo/#codes)

页面只读取仓库内的静态文件，查询和练习留在当前浏览器。用近期版本的 Chrome、Edge、Safari 或 Firefox 打开 `docs/index.html` 即可使用。拆字和速查分别加载压缩字表。页面使用浏览器的 `DecompressionStream` 解压，无第三方脚本、远程字体或后台查询。

## 数据与署名

- 拆字依照 [zamo_chaifen.dict.yaml](../zamo_chaifen.dict.yaml) 的首末部件和墨奇编码，读音取自 [万象单字词库](../dicts/zi.pro.dict.yaml)。依照 [小鹤双拼规则](../zamo_algebra.yaml) 生成双拼。多音字优先展示字频较高的读音，读音与辅码未能匹配时保留字形。复合部件沿用原表的减笔和组合记号。感谢 [墨奇音形](https://github.com/gaboolic/moqiyinxing.github.io) 与 [万象词库](https://github.com/amzxyz/rime-wanxiang-data)。
- 简码来自 [魔然固定字词表的本仓库版本](../moran_fixed_simp.dict.yaml)。原作者为吕奉先、SunShine、小幽幽、ksqsf、sky、Kuroame。保留 [CC BY-SA 4.0+](https://creativecommons.org/licenses/by-sa/4.0/) 许可，改动包括简体增补、权重调整、按编码分组和压缩。感谢 [魔然](https://moran.rimeinn.org/zh-Hans/) 与 [雜然](https://github.com/LightGuOne/zaran)。
- 「实测上屏」取自开启表情、空白用户词库的雑䁿主方案。164 个示例中，154 个为这两轮调频，另有 5 个四码分号选词和 5 个保留首选的例子。另列出 73 个让位单字的完整辅码打法。演示列出部分首页候选。页面不模拟 Rime 实时组句、学习、个人置顶或不同方案的排序。

## 更新页面

在仓库根目录使用 Python 3.10 以上版本运行下列命令。第二条同时生成一个便携 HTML，保留在仓库外。

```sh
python -X utf8 tools/guide.py
python -X utf8 tools/guide.py --offline ../zamo-guide.html
```

修改拆分、读音或固定词表后重新生成并核对两个索引。词库自动同步与网页快照分别维护。实测示例在 `docs/app.js` 的 `tested` 中，调整简码或选词规则时需要用主方案重新测试相关按键。只将网页文件放在 `docs/` 下，安装配方无需打包本页。
