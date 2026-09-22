# 第三方来源说明

本仓库的**应用与工具代码**（`entry/`、`tools/`、`AppScope/`）为原创实现，采用 MIT（见 [LICENSE](LICENSE)）。

但本项目在设计形态与数据上依赖若干上游项目，且这些上游的**实际许可情况与一般说法不同**，特此如实说明，避免读者被错误信息误导。

## 交互与产品形态

[`SteveSuv/remix-words-funny`](https://github.com/SteveSuv/remix-words-funny)

本项目是它的鸿蒙原生重写：词书列表、词表分页、单词详情的信息组织、搜索的包含匹配
与「记忆提示」等产品形态来自该项目的 Web 实现。

该仓库的 `package.json` 声明 `"license": "MIT"`，但**仓库内没有 LICENSE 文件**
（GitHub 因此识别为「无许可」）。此处按其声明署名；若上游后续补充许可文件，请以官方为准。

## 词典数据

[`RealKai42/qwerty-learner`](https://github.com/RealKai42/qwerty-learner)

- 该项目**代码为 GPL-3.0**，不是 MIT。本仓库**没有复制它的任何代码**，词库数据是通过
  `wordsfunny.com` 的公开接口获取的，因此不构成本项目对 GPL 代码的衍生使用。
- 该项目的 README 明确写明：**词典数据来自 [`kajweb/dict`](https://github.com/kajweb/dict)**，
  并非其自身原创。

[`kajweb/dict`](https://github.com/kajweb/dict)

- **没有许可文件**（默认保留所有权利）。它是上述词典数据的实际来源，项目自述为
  「爬取了常见的字典」。

## 本仓库不含词典数据

`wordsfunny.db` 与 `tools/dataset/work/` 下的爬取中间产物**都不入库**（见 `.gitignore`）。

因此本仓库实际包含的是：

- 应用与工具的全部源码
- 抓取、建库与验收脚本（`tools/dataset/`）
- **80 张词书封面**（`entry/src/main/resources/rawfile/wordsfunny/covers/`，抓取自 wordsfunny.com 的 CDN）
- `meta.json`（书单、词数、字节数与 SHA-256，用于校验导入结果）

两点直接后果：

- 克隆后**必须先自行运行抓取流程**才能得到可运行的应用，见 README 的「词库生成」。
- 词典数据与封面的**授权状况取决于上游**，使用者需自行判断能否用于自己的场景。

## 许可范围

本项目的 MIT 许可**只覆盖本仓库的原创代码**，不覆盖词典数据与封面图。
若你打算把词典数据连同代码一起再分发或商用，请先自行确认 `kajweb/dict`（无许可）与
qwerty-learner（代码 GPL-3.0）的情况——本项目无权代其授权。
