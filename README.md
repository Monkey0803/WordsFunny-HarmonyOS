# WordsFunny 单词 · HarmonyOS

[English](README.en.md) | 简体中文

`remix-words-funny` 的鸿蒙原生离线实现。基于 **HarmonyOS NEXT（API 26，Stage 模型，ArkTS）**，
以「离线优先」为核心：词库随安装包内置，无网可用；**本版本不含账号与云同步**，学习数据只保存在本机。

![platform](https://img.shields.io/badge/platform-HarmonyOS%20NEXT%20(API%2026)-blue)
![lang](https://img.shields.io/badge/ArkTS-Stage%20Model-orange)
![license](https://img.shields.io/badge/license-MIT-green)

> **上游许可已核实，与一般说法不同**：本项目代码为 MIT，但
> `RealKai42/qwerty-learner` 实际是 **GPL-3.0**（不是 MIT），词典数据实际来自
> `kajweb/dict`（**无许可**），`SteveSuv/remix-words-funny` 只在 `package.json` 里声明 MIT、
> 仓库内没有 LICENSE 文件。详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
> **本仓库不含词典数据**（DB 与爬取中间产物均不入库）。

## ⚠️ 克隆后第一次运行

仓库**不含** `wordsfunny.db.zip`（体积大且是生成物），所以直接构建出来的应用会在启动时
因缺少词库而失败。先跑一次语料流程：

```sh
node tools/dataset/dataset.mjs catalog       # 拉取书单（80 本）
node tools/dataset/dataset.mjs words         # 逐本拉词表
node tools/dataset/dataset.mjs details       # 逐词拉释义（最慢，可断点续传）
node tools/dataset/dataset.mjs covers        # 封面
node tools/dataset/dataset.mjs sqlite && node tools/dataset/dataset.mjs pack
```

只想要一部分词书时用 `--books <slug,...>`；全量抓取按实测吞吐需要数小时，
详见 [词库生成](#词库生成) 与 [`tools/dataset/README.md`](tools/dataset/README.md)。

## 功能

- **词书**：58 本内置词书（80 本词书去掉 22 本与正序版重复的乱序版）。首页只有
  「我的词书」——**收藏（★）后才出现在首页**，取消收藏即移除；**词书库**页按类型
  （小学 / 初中 / 高中 / 四级 / 六级 / 考研 / 专四 / 专八 / 出国 / 商务）浏览全部词书并收藏，
  每本展示已掌握进度。**全新安装**会默认收藏四级 / 六级 / 考研三本，避免第一个画面是空屏；
  只在首启种一次，升级安装不注入，之后用户怎么增减都不再干预
- **词表**：全部 / 已掌握 / 未掌握 三种视图，20 条分页 + 触底加载
- **单词详情**：音标（美/英）、发音、记忆提示、释义、短语、例句、同义词、同根词，可标记掌握
- **搜索**：跨全部词书检索（与上游一致的包含匹配、300ms 防抖）
- **发音**：优先使用系统**离线 TTS**，无网可用；可选开启在线真人发音（默认关闭，带本地缓存）
- **法务页**：内置《隐私政策》与《用户协议》（设置 → 法律条款）
- **本版不含**：账号登录与云同步。相关实现（`AccountService` / `SyncService` / `CredentialStore` /
  `app-schema.json`）保留在代码中但**未接线**，隐私政策与用户协议也已改为只描述本机数据
- **沉浸光感**：`uiMaterial.ImmersiveMaterial` 沉浸材质 + HDS（`@kit.UIDesignKit`）
  `HdsNavigation` / `HdsTabs` 悬浮页签 + 沉浸式全屏与避让区适配，并按系统材质策略与设备算力降级

## 架构

```
Index (启动引导：导入词库 → 就绪)
 └ MainShell  HdsNavigation + HdsTabs（词书 / 搜索 / 我的 / 设置）
    ├ BooksView 我的词书 ──push──▶ BookStorePage 词书库（按类型浏览 + 收藏）
    │                    └──────▶ WordsPage ──push──▶ WordDetailPage
    ├ SearchView ─push──▶ WordDetailPage
    ├ ProfileView   本机学习数据（无账号）
    └ SettingsView   外观 / 在线发音 / 词库 / 关于 / 法律条款 ──push──▶ DocPage

repository (Book / Word / Progress)   service (Audio / Preferences / ·Account / ·Sync)
        └ DatabaseManager（预置 SQLite 导入 + RdbStore）        └ ·CredentialStore（Asset Store）

`·` 前缀表示本版本保留但未接线的模块
```

### 词库如何进入设备

1. `tools/dataset` 从公开 API 生成 `wordsfunny.db`，打包为
   `rawfile/wordsfunny/db/wordsfunny.db.zip`，并写出 `meta.json`（`dataVersion`、行数、字节数、sha256）。
   建库时按 `SKIP_PATTERNS` 跳过**乱序版**（与其正序版同词同封面，只在排列顺序上不同），
   故随机书单 80 本、实际入库 58 本；`build-report.json` 用 `duplicateBooks` 单独上报这类主动排除。
2. 首次启动（或 `dataVersion` 变化时），`DatabaseManager` 先校验可用空间，然后分块把 zip 从 HAP
   复制到缓存目录，`zlib.decompressFile` 解压到 `<databaseDir>/rdb/wordsfunny/`。
3. 通过 `StoreConfig.customDir = 'wordsfunny'` 让 `relationalStore` **直接打开这份预置库**，
   并用 `meta.words` 校验行数，避免"打开了空库"的静默失败。
   ⚠️ `customDir` 实际解析到 `<databaseDir>/rdb/<customDir>/`，而 SDK 只说"相对于数据库目录"。
   解压路径必须带上这层 `rdb`，否则 store 会在旁边**新建一个空库且不报错**——该问题已在
   模拟器（HarmonyOS 7.0.0.23）与真机（PLR-AL00 / 7.0.0.107）复现并修复。
4. 应用运行时用幂等 DDL 创建本地表（`StarBook`、`WordProgress`、`PendingOp`）。
5. 重新导入时会连同 store 的 `-wal`/`-shm`/`-dwr`/`-compare` sidecar 一起删除；若打开仍失败
   （例如上个版本留下的半成品库），`init` 会**自动重建一次**再打开，而不是让应用停在
   `14800011 database corrupted` 上等人清数据。该问题已在真机（PLR-AL00 / 7.0.0.107）上复现并修复。

### 多账号隔离（本版本未启用）

本地表的每一行都带 `ownerKey`，本版本恒为 `local`。保留该字段是为了后续版本接入账号时
无需迁移数据；接入后未登录为 `local`、登录后为华为账号 `unionID`，切换账号互不可见。

### 云同步（本版本未启用）

`service/SyncService.ets` 保留但没有任何入口调用，`PendingOp` 队列只在本地累积。
启用时的设计如下，供后续版本参考：

- 每次本地写入同时入 `PendingOp` 队列（同一实体同一键会合并）
- 同步 = 推送本地行 + 推送删除墓碑 → 拉取远端 → 按 `updatedAt` **后写胜出**合并
- 删除使用 `deleted` 墓碑，避免"一端删除后被另一端拉回"
- 断网时全部功能可用，队列累积待下次同步

## 构建

```sh
DEVECO_JAVA=/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home
DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk \
JAVA_HOME="$DEVECO_JAVA" PATH="$DEVECO_JAVA/bin:$PATH" \
/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  assembleHap --mode module -p product=default --no-daemon
# 产物：entry/build/default/outputs/default/*.hap
```

安装与启动（需已连接真机或模拟器）：

```sh
# 模拟器可直接装未签名包；真机必须用 entry-default-signed.hap
hdc install -r entry/build/default/outputs/default/entry-default-signed.hap
hdc shell aa start -a EntryAbility -b com.learnenglish.wordsfunny
```

> **签名与产物**：`build-profile.json5` 入库时 `signingConfigs` 为空，构建产出
> `entry-default-unsigned.hap`（**只能装到本地模拟器**，真机报 `9568320 no signature file`）。
> 需要真机包时先用 DevEco Studio 配置自动签名（`File → Project Structure → Signing Configs`），
> 再把那份机器相关的配置移出仓库：
>
> ```sh
> node tools/sign/signing.mjs apply   # 从本地快照注入，然后 hvigorw 产出 entry-default-signed.hap
> node tools/sign/signing.mjs save    # 提交前执行：快照到不入库的 signing.local.json5 并把入库文件置空
> node tools/sign/signing.mjs status  # 查看当前处于 APPLIED 还是 CLEAN
> ```
>
> hvigor 没有签名配置的本地覆盖机制，所以真配置只能存在不入库的 `signing.local.json5` 里
> （内含本机绝对路径与设备绑定口令）。

## 词库生成

见 [`tools/dataset/README.md`](tools/dataset/README.md)。流程可断点续传：

```sh
node tools/dataset/dataset.mjs details --order size
node tools/dataset/dataset.mjs sqlite && node tools/dataset/dataset.mjs pack
```

**出包与验收固定为一条命令**（`sqlite` → `pack` → `schema-check` → `assembleHap` → 产物校验）：

```sh
node tools/dataset/accept.mjs                 # 全流程；--no-build 跳过 HAP 编译
node tools/dataset/accept.mjs --require-all   # 最终门禁：有词书未抓完即失败（退出码 1）
node tools/dataset/accept.mjs --keep-going    # 一步失败也跑完，最后汇总所有失败项
```

它不只跑流程，还会**校验产物**：`meta.json` 与 `build-report.json` 的书数/词数/详情行数、
未抓取清单是否等于「目录里既没入库、也不是主动跳过的乱序版」、DB 的字节数与 SHA-256、
zip 内 DB 与磁盘 DB 是否逐字节一致，
以及 HAP 里是否真的打进了新语料（`meta.json` 逐字节、DB zip 按 SHA-256、`app-schema.json` 存在）。
DevEco 路径取自 `$DEVECO_HOME`（默认 `/Applications/DevEco-Studio.app/Contents`），
无 DevEco 时用 `--no-build`。

> **实测吞吐**：全量 152,542 词，每词 5 次 RPC。2026-09-22 这轮 12:15 起跑，速率在
> **1.5–4.4 词/秒之间波动**，取决于服务端响应快慢（日志里几乎没有 429，不是客户端被限流）。
> 同一天测得：14:01–14:03 为 1.54 词/秒，14:05–14:26 均值 3.04，14:26–14:29 回到 4.33。
> 所以全量剩余时间只能给区间——按 4.3 词/秒约 8 小时，按 3.0 约 11 小时，赶上慢窗口更久。
> 估速率请直接数行 `cat tools/dataset/work/details/*.jsonl | wc -l`；
> `status` 的 `details done` **只统计已写出 `.jsonl.done` 的书**，不含当前书进度，
> 一本书跑完前它不会变化，不能用它估 ETA。

只想补一部分词书时用 `--books`。当前进度：目录 80 本 / 152,542 词，已入库 **58 本 / 52,187 词**；
剩余未抓 15 本 / 87,928 词，其中**真正的内容只有 11 本 / 64,299 词**，另外 4 本是乱序版
（抓了也会被 `SKIP_PATTERNS` 丢）。剩余量最大的是 GRE / TOEFL / SAT / Level8 这几本，
它们合计约占 5.7 万词，跳过可把剩余量压到 1 万词以内：

```sh
# 只补小而常用的
node tools/dataset/dataset.mjs details --books CET4_2,KaoYan_2,Level4_2,TOEFL_3
# 先看还剩哪些没抓
node tools/dataset/dataset.mjs status
```

## 上线前必须完成的配置

### 1. 签名与包名
`com.learnenglish.wordsfunny` 是占位包名，需替换为自有域名并在 AppGallery Connect 注册一致的应用。

### 2. 华为账号（Account Kit）—— 本版本未启用
本版本不提供登录入口，因此**无需**配置 Client ID、scope 或签名指纹
（`entry/src/main/module.json5` 里的 `client_id` 占位符本版本不会被读取，保留以便后续启用）。
以下是后续版本重新接入时的清单：

- AGC 应用需配置**签名证书 SHA-256 指纹**，否则报 `1001500001`
- `entry/src/main/module.json5` 中的 `client_id` 需替换为真实 AGC Client ID（当前为占位值）
- 需申请华为账号 `profile` scope（用于昵称/头像）
- 登录入口已是官方 `LoginWithHuaweiIDButton`，协议弹窗由 Account Kit 承载
  （`setAgreementStatus(NOT_ACCEPTED)`）。该组件只返回
  `unionID/openID/authorizationCode/idToken`，因此昵称与头像改由
  `AccountService.enrichProfile()` 在登录成功后**补取**：用户拒绝或调用失败时回落到
  「华为账号用户」，不影响登录与同步
- **待真机确认**：补取 profile 会额外触发一次系统授权页，需确认实际观感是否可接受

### 3. 云同步（AGC Cloud Foundation）—— 本版本未启用
本版本不上传任何数据，因此无需开通云数据库。以下是后续版本启用时的清单：

- 开通 AGC **云数据库**，创建对象类型 `WordProgressEntity`、`StarBookEntity`
  （字段见 `service/SyncService.ets`）
- 仓库里的 `entry/src/main/resources/rawfile/app-schema.json` 是**按 AGC 导出格式手写的草稿**，
  用来锁定字段、主键与权限；上架前必须用 AGC 控制台导出的同名文件覆盖，否则会与云侧版本不匹配
- **安全待办**：同步查询按 `unionId` 过滤是在端侧完成的，而 AGC 权限模型无法表达
  「只能读写自己 unionId 的行」。草稿已不开放 `World` 读权限，但 `Authenticated` 仍可读到其他用户的记录。
  正式上线前应改为按数据创建者隔离，或经云函数中转鉴权
- `AuthProvider.getAccessToken` 需要返回 AGC 可接受的凭据；当前实现返回登录时保存的
  Huawei ID `idToken`。若 AGC 侧要求其它凭据，需改为经云函数中转

### 4. 隐私政策与用户协议页
已实现：正文在 `common/Documents.ets`，页面为 `pages/DocPage.ets`（NavDestination），
入口在「设置 → 法律条款」。正文已按「无账号、无云同步、数据只在本机」改写，
并在模拟器与真机上验证过渲染。

- **待填写**：`Documents.ets` 顶部的 `DEVELOPER_CONTACT` 仍是占位文本，上架前必须替换为
  真实联系方式，并在 AGC 上架资料中填写同一份隐私政策
- 正文为通用模板，尚未经过法务审阅

## 已知限制

- **本版本不含账号与云同步**，所以 `AccountService` / `SyncService` / `AuthProvider` 的凭据链路
  仍未在真机走通；代码保留，接入前需一并恢复隐私政策中的账号章节，避免政策与实际能力不符
- 未做评论/点赞（上游这些功能依赖自建服务端）
- 学习日历未实现
- **离线发音在真机（PLR-AL00 / HarmonyOS 7.0.0.107）不可用**：CoreSpeechKit 报
  `1002300005 HyVoiceSynthesizer: Invalid relative path`，疑似设备侧离线语音资源缺失。
  UI 已优雅降级（toast 提示可开启在线发音），在线发音回落在真机实测可用
- 法务页正文是通用模板，未经法务审阅；开发者联系方式仍是占位文本
- 沉浸光感的一镜到底转场、折叠屏形态适配尚未覆盖；材质降级策略未客观验证

## 🙏 鸣谢

- 产品形态与词典数据来自 [`SteveSuv/remix-words-funny`](https://github.com/SteveSuv/remix-words-funny)，
  其 `package.json` 声明 MIT（仓库内无 LICENSE 文件）
- 词典数据可追溯到 [`RealKai42/qwerty-learner`](https://github.com/RealKai42/qwerty-learner)
  （**代码 GPL-3.0**）与 [`kajweb/dict`](https://github.com/kajweb/dict)（**无许可**）；
  本项目**未复制 qwerty-learner 的任何代码**
- 许可证链路的完整说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)

## 📄 License

本仓库的原创代码采用 [MIT](LICENSE)。

**MIT 不覆盖词典数据与封面图**——它们的授权状况取决于上游，详见
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
