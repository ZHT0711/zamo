# 雑䁿

雑䁿是一套以 **小鹤双拼 + 墨奇码** 为主的个人 Rime 配置。平时可以只打双拼，遇到重码时直接在音节后加墨奇辅助码。整句输入使用万象词库和语法模型，字词候选结合魔然的固定字词表、PIN 置顶和候选重排。

[墨奇拆字](https://zht0711.github.io/zamo/#split) · [输入技巧](https://zht0711.github.io/zamo/#tips) · [简码速查](https://zht0711.github.io/zamo/#codes) · [离线使用与数据来源](tools/README.md)

## 安装与更新

### 方式一：使用东风破（Rime Plum）一键安装与更新（推荐）

本仓库根目录提供标准 [东风破（Plum）](https://github.com/rime/plum) 配方，支持一键首次安装、安全更新托管文件，以及仅更新词库：

| 场景 | 东风破命令 | 说明 |
| --- | --- | --- |
| 首次安装 | `bash rime-install ZHT0711/zamo` | 安装全部方案、词库、`lua/`、`opencc/`，以及初始 `.custom.yaml`、`custom_phrase.txt`、`lua/data/tips_user.txt`。 |
| 日常安全更新 | `bash rime-install ZHT0711/zamo:update` | 仅刷新托管方案、词库、`lua/` 与 `opencc/`；**不会覆盖** `user.yaml`、`installation.yaml`、`*.userdb/`、`*.custom.yaml`、`custom_phrase.txt` 和 `lua/data/tips_user.txt`。 |
| 仅更新词库 | `bash rime-install ZHT0711/zamo:dicts` | 仅刷新 `zamo_pro.dict.yaml` 和 `dicts/` 下的词库文件。 |

### 下载万象语法模型（无需改名）

主方案 `zamo_pro.schema.yaml` 直接引用上游模型名 `wanxiang-lts-zh-hans`。请从 [万象语法模型发布页](https://github.com/amzxyz/rime-wanxiang-data/releases/tag/LTS) 下载 `wanxiang-lts-zh-hans.gram`，直接放入 Rime 用户文件夹根目录（与 `zamo_pro.schema.yaml` 同级），**无需重命名**。

例如在终端中直接下载到用户文件夹（将 `<RIME_USER_DIR>` 替换为下表对应路径）：

```bash
curl -fL -o "<RIME_USER_DIR>/wanxiang-lts-zh-hans.gram" \
  "https://github.com/amzxyz/rime-wanxiang-data/releases/download/LTS/wanxiang-lts-zh-hans.gram"
```

> **缺失提示**：`wanxiang-lts-zh-hans.gram` 因体积较大不随本仓库或东风破配方打包。若用户文件夹中缺少该文件，Rime 仍可部署但会静默退化为仅按词库权重排序，整句命中率会明显下降；此时 `zamo_pro` 在初始化阶段会在 Rime 日志中输出一条缺失警告（`[zamo] grammar file 'wanxiang-lts-zh-hans.gram' not found`），按上述命令下载到用户文件夹根目录并重新部署即可恢复语法打分。
>
> **旧版本迁移提示**：如果此前按旧说明将模型文件重命名为 `zamo-lts-zh-hans.gram`，更新后直接将其改回 `wanxiang-lts-zh-hans.gram` 即可；若暂不改名，可在 `zamo_pro.custom.yaml` 的 `patch` 下添加 `grammar/language: zamo-lts-zh-hans` 后重新部署。

### 各平台部署说明

| 平台与客户端 | 用户文件夹路径 | 安装与部署要点 |
| --- | --- | --- |
| **Windows（小狼毫 Weasel）** | `%APPDATA%\Rime` | 安装 [小狼毫](https://github.com/rime/weasel/releases)。右键托盘图标打开「用户文件夹」备份现有配置；在 Git Bash 中用 `rime_dir="$APPDATA/Rime" bash rime-install ZHT0711/zamo` 安装（或手动复制），放入 `wanxiang-lts-zh-hans.gram`，右键托盘选择「重新部署」，按 `Ctrl` + `` ` `` 选择 **雑䁿**。 |
| **macOS（鼠须管 Squirrel）** | `~/Library/Rime` | 安装 [鼠须管](https://rime.im/)。在终端运行 `rime_frontend=squirrel bash rime-install ZHT0711/zamo`（更新用 `ZHT0711/zamo:update`），放入 `wanxiang-lts-zh-hans.gram`，点击顶部菜单栏鼠须管图标选择「重新部署」。 |
| **Linux（fcitx5-rime / ibus-rime）** | `~/.local/share/fcitx5/rime` 或 `~/.config/ibus/rime` | 在终端运行 `rime_frontend=fcitx5-rime bash rime-install ZHT0711/zamo`（IBus 用 `rime_frontend=ibus-rime`，更新用 `ZHT0711/zamo:update`），放入 `wanxiang-lts-zh-hans.gram` 后在输入法托盘执行「重新部署」。 |
| **Android（同文输入法 Trime）** | `/sdcard/rime`（以同文「设置 -> 目录」为准） | 下载仓库文件，将托管的根目录 YAML、初始 `.custom.yaml`、`custom_phrase.txt`、`dicts/`、`lua/`、`opencc/` 以及 `wanxiang-lts-zh-hans.gram` 按原层级放入同文数据目录，然后在同文设置中点击「部署」。日常更新时跳过 `user.yaml`、`installation.yaml`、`*.userdb/`、`*.custom.yaml`、`custom_phrase.txt` 和 `lua/data/tips_user.txt`。 |
| **iOS（仓输入法 / 元书 Hamster）** | 应用内 `RIME` 目录 | 通过系统「文件」App 或应用内 Wi-Fi 文件传输，将上述配置目录与 `wanxiang-lts-zh-hans.gram` 放入 `RIME` 根目录（与 `zamo_pro.schema.yaml` 同级），然后在应用中执行「重新部署」。日常更新时同样保留个人补丁、`custom_phrase.txt`、`lua/data/tips_user.txt` 与 `*.userdb/`。 |

### 方式二：手动复制安装与更新

1. 备份现有 Rime 用户文件夹。
2. 下载或克隆本仓库，将根目录的方案、字典、配置 YAML 文件和 `custom_phrase.txt`，以及 `dicts/`、`lua/`、`opencc/` 按原有层级复制到用户文件夹（无需复制 `.github/`、`profiling/` 或配方文件）。
3. 保留本机的 `user.yaml`、`installation.yaml` 和 `*.userdb/`；日常手动更新时同时保留已修改的 `*.custom.yaml`、`custom_phrase.txt` 和 `lua/data/tips_user.txt`（如需新增配置项，合并到对应 `.custom.yaml` 的 `patch` 中）。
4. 放入 `wanxiang-lts-zh-hans.gram`，重新部署后选择 **雑䁿**。

## 墨奇辅助码

墨奇码按字形拆分，取首末部件的音托。双拼负责读音，墨奇辅助码用来缩小同音候选范围。[墨奇音形文档](https://github.com/gaboolic/moqiyinxing.github.io)

以「好」为例，小鹤双拼是 `hc`，墨奇码是 `nz`。

| 输入 | 用法 |
| --- | --- |
| `hc` | 纯双拼，平时可以照常打词和句子。 |
| `hcn` | 加第一位辅助码 `n`。码表把「好彩年」安排在首选，「好」仍可选。 |
| `hcnz` | 加两位完整辅助码 `nz`，进一步筛选。 |
| `hc9nz` | 用 `9` 指定三声，再加完整辅助码。 |

输入双拼后也可以按 `@` 显示辅助码提示，再补码筛选，例如 `hc@nz`。四个字母被切成两个双拼音节时，可以在两位辅助码后加 `/`，例如 `hcnz/`，再选字上屏。

## 简码和候选

相关编码可以分工。以「好」为例，`hc` 用两码出「好」，`hcn` 把首选留给「好彩年」，知道完整墨奇码时也可用 `hcnz/` 选字。

- 简码由固定字词表提供。自定义短语和 PIN 可按具体编码设置首选。[固定字词表](moran_fixed_simp.dict.yaml) · [自定义短语](custom_phrase.txt)
- 主方案的 Lua 翻译器连接固定码表、整句翻译和动态词频。四码输入既可能是两个双拼音节，也可能是一个带两位辅码的单字。词语的「出简让全」还会结合补码前的首选和按键间隔调整顺序。[主方案配置](zamo_pro.schema.yaml) · [Lua 翻译器](lua/mylua/pseudo_moran.lua)
- 中英混输有独立翻译器，也使用部分带 `/` 的编码。例如 `zip` 的固定首选是「自」，`zip/` 可以输入「7-Zip」。[混输配置](zamo_mixedcode.schema.yaml)
- 标点符号也可置顶。输入 `/dn`，选中 `⌘` 后按 `Ctrl+T`，下次输入 `/dn` 就能看到它排在第一位。再按一次可取消置顶。

## 常用输入

| 想做什么 | 怎么输入 |
| --- | --- |
| 固定当前首选 | 在中文组字过程中，已有首选候选时按句号 `.`，为首选对应的音节补上大写辅助码。紧接着按退格可恢复原输入。 |
| 英文造词 | 输入 `hello/world` 后连按两次反引号，可选 `hello world`、`Hello World` 或 `HELLO WORLD`。自己指定大小写时保留原拼写。 |
| 重复上屏 | 输入 `q/` 重复上次上屏的内容。需要直接读取上屏历史时，可在个人补丁中设置 `quick_repeat/lua_commit: true`。 |
| 拆分或笔画反查 | 从空输入开始，先按反引号，再输入部件或笔画编码。 |
| 按声调筛选 | 在双拼音节后加 `7`、`8`、`9`、`0`，分别对应一至四声。例如 `hc9` 对应三声的「好」。 |

## 自定义

| 想改什么 | 修改入口 |
| --- | --- |
| 候选数量、方案顺序、中英文切换键 | [default.custom.yaml](default.custom.yaml) |
| 主方案的双拼、辅助码、三选键、注释提示 | [zamo_pro.custom.yaml](zamo_pro.custom.yaml) |
| 小狼毫候选窗的字体、字号和布局 | [weasel.custom.yaml](weasel.custom.yaml) |
| 「魔然·字詞」的个人设置 | [moran_fixed.custom.yaml](moran_fixed.custom.yaml) |
| 固定短语 | [custom_phrase.txt](custom_phrase.txt) |
| 自定义超级提示 | [lua/data/tips_user.txt](lua/data/tips_user.txt) |
| 标点、斜杠符号、成对符号和快符 | [zamo_symbols.yaml](zamo_symbols.yaml) |
| 主方案加载的词库 | [zamo_pro.dict.yaml](zamo_pro.dict.yaml) 的 `import_tables`，词库文件在 [dicts/](dicts/) |
| 双拼和辅助码规则 | [zamo_algebra.yaml](zamo_algebra.yaml) |

新增设置时写进对应 `.custom.yaml` 已有的 `patch`，用空格缩进。保留 `7`、`8`、`9`、`0` 作为声调键时，候选数量最多设为 6。保存后重新部署。[Rime 定制指南](https://github.com/rime/home/wiki/CustomizationGuide)

主翻译器默认将 Lua 垃圾回收交给宿主。元书 4.0.0 (765) 已包含 [librime-lua #442](https://github.com/hchunhui/librime-lua/pull/442)，不需要手动步进。如果个人补丁里原来设置了正数的 `moran/gc_step_interval`，请移除或设为 `0` 并重新部署。仅在旧插件上确认有内存问题时，再在 `zamo_pro.custom.yaml` 的 `patch` 内设 `moran/gc_step_interval: 8`（每 8 次查询额外执行一次 GC 步进；`1` 表示每次）。这个设置不修改 Lua 的全局 GC 模式。

主方案还会加载拆分注释、英文混输和字集过滤等依赖。复制配置时请保留完整的方案与词库文件。`build/` 由部署生成，`*.userdb/` 保存本机用户数据。

## 参考与致谢

- 魔然提供固定字词、PIN 和候选重排机制。[rime-moran](https://github.com/rimeinn/rime-moran)
- 雜然提供固定字词与整句候选并用的实现参考。[zaran](https://github.com/LightGuOne/zaran) · [拼写规则](https://github.com/LightGuOne/zaran/blob/main/zaran_algebra.yaml#L36-L49)
- 万象提供主方案所用的词库与语法模型。[万象拼音](https://github.com/amzxyz/rime-wanxiang) · [万象词库与模型](https://github.com/amzxyz/rime-wanxiang-data)
