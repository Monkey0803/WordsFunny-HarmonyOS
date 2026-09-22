# WordsFunny 单词 · HarmonyOS

`remix-words-funny` 的鸿蒙原生离线实现。基于 **HarmonyOS NEXT（API 26，Stage 模型，ArkTS）**，
以「离线优先」为核心：词库随安装包内置，无网可用；登录华为账号后学习进度可经 AGC 云数据库跨设备同步。

- 上游 Web 项目：`SteveSuv/remix-words-funny`（MIT）
- 词库数据上游：`RealKai42/qwerty-learner`（MIT）

## 功能

- **词书**：80 本词书，收藏（★）与「只看收藏」筛选，展示每本书已掌握进度
- **词表**：全部 / 已掌握 / 未掌握 三种视图，20 条分页 + 触底加载
- **单词详情**：音标（美/英）、发音、记忆提示、释义、短语、例句、同义词、同根词，可标记掌握
- **搜索**：跨全部词书检索（与上游一致的包含匹配、300ms 防抖）
- **发音**：优先使用系统**离线 TTS**，无网可用；可选开启在线真人发音（默认关闭，带本地缓存）
- **账号与同步**：华为账号登录（`@kit.AccountKit`）→ `unionID` 作为数据归属键 → AGC 云数据库同步
- **沉浸光感**：`uiMaterial.ImmersiveMaterial` 沉浸材质 + HDS（`@kit.UIDesignKit`）
  `HdsNavigation` / `HdsTabs` 悬浮页签 + 沉浸式全屏与避让区适配，并按系统材质策略与设备算力降级

## 架构

```
Index (启动引导：导入词库 → 就绪)
 └ MainShell  HdsNavigation + HdsTabs（词书 / 搜索 / 我的 / 设置）
    ├ BooksView ──push──▶ WordsPage ──push──▶ WordDetailPage
    ├ SearchView ─push──▶ WordDetailPage
    ├ ProfileView   华为账号 + 云同步
    └ SettingsView   外观 / 在线发音 / 词库 / 关于

repository (Book / Word / Progress)   service (Audio / Account / Sync / Preferences)
        └ DatabaseManager（预置 SQLite 导入 + RdbStore）        └ CredentialStore（Asset Store）
```

### 词库如何进入设备

1. `tools/dataset` 从公开 API 生成 `wordsfunny.db`，打包为
   `rawfile/wordsfunny/db/wordsfunny.db.zip`，并写出 `meta.json`（`dataVersion`、行数、字节数、sha256）。
2. 首次启动（或 `dataVersion` 变化时），`DatabaseManager` 先校验可用空间，然后分块把 zip 从 HAP
   复制到缓存目录，`zlib.decompressFile` 解压到 `<databaseDir>/wordsfunny/`。
3. 通过 `StoreConfig.customDir = 'wordsfunny'` 让 `relationalStore` **直接打开这份预置库**，
   并用 `meta.words` 校验行数，避免"打开了空库"的静默失败。
4. 应用运行时用幂等 DDL 创建本地表（`StarBook`、`WordProgress`、`PendingOp`）。

### 多账号隔离

本地表的每一行都带 `ownerKey`：未登录为 `local`，登录后为华为账号 `unionID`。
切换账号互不可见，退出登录也不会丢失本机进度。

### 云同步

本地库始终是读写真源，云同步只做对账：

- 每次本地写入同时入 `PendingOp` 队列（同一实体同一键会合并）
- 同步 = 推送本地行 + 推送删除墓碑 → 拉取远端 → 按 `updatedAt` **后写胜出**合并
- 删除使用 `deleted` 墓碑，避免"一端删除后被另一端拉回"
- 未登录或断网时全部功能可用，队列累积待下次同步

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
hdc install -r entry/build/default/outputs/default/entry-default-unsigned.hap
hdc shell aa start -a EntryAbility -b com.learnenglish.wordsfunny
```

> 当前 `build-profile.json5` 未配置签名，构建产出未签名 HAP。真机安装前需在 DevEco Studio
> 中配置自动签名（`signingConfigs`）。

## 词库生成

见 [`tools/dataset/README.md`](tools/dataset/README.md)。完整语料约需 9–10 小时
（公开 API 有约 22 req/s 的节流）；流程可断点续传：

```sh
node tools/dataset/dataset.mjs details --order size
node tools/dataset/dataset.mjs sqlite && node tools/dataset/dataset.mjs pack
```

## 上线前必须完成的配置

### 1. 签名与包名
`com.learnenglish.wordsfunny` 是占位包名，需替换为自有域名并在 AppGallery Connect 注册一致的应用。

### 2. 华为账号（Account Kit）
- AGC 应用需配置**签名证书 SHA-256 指纹**，否则报 `1001500001`
- `entry/src/main/module.json5` 中的 `client_id` 需替换为真实 AGC Client ID（当前为占位值）
- 需申请华为账号 `profile` scope（用于昵称/头像）
- **合规待办**：正式上架应改用官方 `LoginWithHuaweiIDButton` 组件承载隐私协议 UI，
  当前 `ProfileView` 用普通按钮调用同一套 Account Kit 授权接口

### 3. 云同步（AGC Cloud Foundation）
- 开通 AGC **云数据库**，创建对象类型 `WordProgressEntity`、`StarBookEntity`
  （字段见 `service/SyncService.ets`），并导出 `app-schema.json` 放入
  `entry/src/main/resources/rawfile/`
- `AuthProvider.getAccessToken` 需要返回 AGC 可接受的凭据；当前实现返回登录时保存的
  Huawei ID `idToken`。若 AGC 侧要求其它凭据，需改为经云函数中转

### 4. 隐私政策与用户协议页
上架必需，尚未实现。

## 已知限制

- 未做账号/评论/点赞（上游这些功能依赖自建服务端）
- 学习日历未实现
- `AuthProvider` 凭据链路未在真机验证（本机无可用设备/模拟器）
- 沉浸光感的一镜到底转场、折叠屏形态适配尚未覆盖
