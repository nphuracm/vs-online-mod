# vs-online-mod

**svc27 默认连接正式服**（`https://api-svc.8mi.tech` / `https://vsol-svc.8mi.tech`）。

从测试服迁移时，升级不会覆盖已有的 `vsonline` 配置。请先在游戏内退出测试账号并关闭游戏，再将 `server` 和 `frontend` 改为下方示例中的正式服地址。如有指向测试服的 `ws` 字段，请删除该字段。重新启动游戏后登录正式服。

让 **vivid/stasis** 脱离 Steam、接入自定义服务器（[vs-server-go](https://github.com/vivid-stasis-revival/vs-server-go)）的联网 mod，按 [vsml](https://github.com/vivid-stasis-revival/vsml) 格式编写。

## 设计要点

- **联网开关**：「Custom Server」默认关闭，联网功能使用 Steam。开启后使用自定义服务器。本地回放不需要登录。
- **异步**：在 `oCoroutineManager` 的 HTTP 和 Networking 事件中保留原版协程钩子，再调用 VS Online 的事件处理函数。
- **WebSocket**：GameMaker 原生 `network_socket_wss` / `network_socket_ws`（TLS 由 runner 做）。
- **成绩隔离**：自定义服务器时使用带后缀的独立存档文件，不污染原版成绩。

## 配置文件

游戏存档目录（`working_directory`）下的 **`vsonline`**（JSON，无扩展名，mod 首次运行会自动创建默认文件）：

```json
{
  "server": "https://api-svc.8mi.tech",
  "frontend": "https://vsol-svc.8mi.tech"
}
```

字段：
| 字段 | 说明 |
|---|---|
| `server` | REST / API base URL（必填；默认 `https://api-svc.8mi.tech`） |
| `frontend` | 账号站 / 设备流页面（默认 `https://vsol-svc.8mi.tech`） |
| `ws` | 大厅 WebSocket 地址（可选；不写则 `https://主机` → `wss://主机`，`http://` → `ws://`） |
| `playerId` / `token` | 服务器身份（mod 自动写入） |
| `refresh_token` | OAuth2 设备流刷新令牌（30 天，启动时自动旋转刷新） |
| `email` | 账号邮箱（设备流登录时由 mod 写入） |
| `name` / `avatar` | 玩家名 / 头像（mod 自动写入） |

## 登录（OAuth2 设备流）与账号状态

设置 → VS Online 页面现在有四个选项：

| 选项 | 作用 |
|---|---|
| Custom Server | 总开关（Steam / 自定义服务器） |
| Use Legacy Worldcross Lobby | 使用旧版大厅入口 |
| Account Management | 查看账号状态、通过设备流登录或退出登录 |
| Doctor | 检查服务器、会话、WebSocket、原生组件、清单摘要和游戏数据文件 |

Doctor 中用上下键选择检查项，左右键翻阅详情，F5 重新检查，C 复制诊断报告，Esc 返回。详情会列出检测依据，例如 Reaver Engine 的查询值与返回值、摘要测试的输入和实际与预期 SHA-256。服务器主机名和游戏数据文件名仅在界面显示，不写入报告。Steam 模式下 Doctor 不发送探测请求。Session 仅验证现有令牌，不能据此判断是否有上传成绩的权限。

Audio setting 显示当前选择的音频后端，Reaver Engine 检查已加载的引擎能否响应音频 VFS 查询。即使后者通过，选择 GameMaker 音频仍会阻止 Download Play。Download Play 一项显示本地音频和图片解码检查发现的首个阻碍。更换 DLL 后请重启游戏，再检查已加载的组件。

Replay writer 显示后台保存接口是否已初始化，Replay VFS 使用已知输入测试 SHA-256。Mod conflicts 复用启动时对独立版 ReplayMod、betterWP 和 Custom Songs 的冲突检查。启动时已拦截的冲突需要先解决才能进入 Doctor。

Replay capture 和 Playback 分别保留本次启动中最近一次游玩和回放的观测数据。手动完成一首有判定的谱面，再打开 Doctor。Replay capture 会比较游戏判定数、回放判定数和帧数。独立计数只统计歌曲开始后未暂停且时间推进的步骤，回放还包含前奏和暂停帧。自动播放、编辑器预览或禁止录制的对局显示 N/A，中途退出或没有判定时显示 UNTESTED。

Playback 显示回放调度次数、播放进度、血条判定和结算界面活动。正常游玩有判定但没有录制帧或判定记录时，请检查加载器是否支持 `codepatches.final.json`，以及其他模组是否覆盖了相关事件。Doctor 只能指出实际运行中出现的异常，无法确认补丁缺失的原因。F5 不会重新游玩或重放。

选中 Game client 后，先核对文件名。通过启动器选取文件时，推断出的文件可能与实际加载的文件不同。使用 v11 或更高版本的原生组件时，按确认键计算该文件的 SHA-256（游戏可能暂停数秒），再次确认复制摘要。摘要只用于标识文件。

- 登录后 access token（24h）+ refresh token（30 天）持久化；**每次启动游戏，custom server 模式下先自动刷新身份（refresh token 旋转）**，无需重新登录；失效才需要重新走设备流。
- **游客 / 未登录封锁**：自动铸造的游客身份（只有 playerId + token，无账号）**不能使用任何在线功能**——
  登录前无法浏览/下载/更新线上谱、无法开/加入大厅、无法上传/查看榜单、无法同步成就；**只能游玩已下载的本地谱**。
  登录成功后这些功能自动解锁。

## 启动自动检查更新

custom server + 已登录账号启动游戏时，身份刷新完成后会自动探测服务器连通性；
连通则调用 `POST /api/v1/charts/check-updates` 检查已记录下载是否有更新，
结果写入日志并在 `global.vs_updates_available` 记录（游客不执行该检查）。


## 目录结构

```
vs-online-mod/
├── Plan.md                     # 功能设计
├── codepatches.json            # 游戏代码补丁清单
├── codepatches/                # 补丁片段（ExternalFile）
│   ├── mod_info.gml            #   注册到 global.vml_mods + 初始化
│   ├── add_options.gml         #   define_options 注入「Custom Server」开关
│   ├── send_packet.gml         #   send_packet 按 bool 分流
│   ├── home_downloader_button.gml  # 首页「Chart Downloader」入口
│   ├── leaderboard_download.gml    #   选曲榜单走 /charts/scores
│   ├── leaderboard_friends.gml     #   好友榜走 /charts/scores/friends
│   └── bwp_*.gml                   #   吸收的 betterWP 联机增强
├── codes/                      # 新增 GML 代码条目
│   ├── gml_GlobalScript_vs_online_mod.gml   # mod 核心（config/开关/选项）
│   ├── gml_GlobalScript_vs_online_api.gml   # REST / 身份 / 成绩 / 成就 / B40
│   ├── gml_GlobalScript_vs_online_lobby.gml # 大厅 REST + WS 中继
│   ├── gml_GlobalScript_vs_ws.gml           # 原生 network_socket_wss / ws
│   ├── gml_GlobalScript_vs_localcharts.gml  # 本地谱扫描/跳转选曲/重载
│   ├── gml_GlobalScript_vs_dlmgr.gml        # 下载管理器 web 层
│   ├── gml_GlobalScript_vs_dlbr.gml         # 下载器 UI（具名脚本，避免对象匿名函数）
│   ├── gml_GlobalScript_vs_auth.gml         # 登录面板动作
│   ├── gml_GlobalScript_SuggestSongPacket.gml
│   └── gml_Object_vs_downloader_browser_*   # 下载管理器界面（只留实例变量）
├── raw/vsol_archive.dll                     # 受保护谱面的内存解包组件
├── raw/csm_vfs_image.dll                    # 内置 Windows VFS 图片解码器
├── vendor/csm-vfs-image/                   # 图片解码器源码
├── objects/vs_downloader_browser.json
├── sprites/sp_icon_vs_local_0.png           # 首页按钮图标
└── fonts/                     # CSM 的 CJK 点阵字体（FontReplacer）
```

## 内置 ReplayMod 2

VS Online 自带判定帧录制、回放、加密保存和播放速度控制。请移除独立版 ReplayMod 和 ReplayMod 2，再重新构建游戏。重复补丁会导致构建失败。

课程模式按单曲录制，每首歌保留开局时的实际血量。回放支持 COURSE、Horizon、Apocalypse、HEXIMA 和 VS Online 自定义血条。回放不推进课程进度。

正常打完或血条耗尽时，游戏自动把 VSR6 文件保存到存档目录的 `Replays/`。在主菜单选择 **Replay** 打开文件。在 **System Options → Replays** 设置加密。本地加密只适用于存档。联网提交成绩时，客户端会另行上传可用的回放。回放缺失不影响成绩提交。

**公开排行榜的回放默认公开。** 单曲回放包含游戏内昵称、设置、输入和判定记录。在线段位的每一关都有单独的回放。段位成绩提交成功后，客户端上传各关的回放。比赛房间的直播仅供组织者观看。比赛回放仅供组织者和对应选手下载。

客户端按服务器和玩家分开保存 `vsol-evidence/` 中的待传文件。回到非游玩场景后，客户端自动重试临时失败的上传。服务器拒绝的回放保留为 `.rejected` 文件。

普通 Download Play 回放优先使用谱面和修饰文件哈希都一致的本地副本。没有匹配副本时，选择 **DOWNLOAD & PLAY** 请求原版本。服务器仍需授权。回放文件不包含歌曲资源。

参阅[回放说明](docs/replay/README.md)和[构建及测试步骤](docs/replay/NOTES.md)。

## 内置 CSM（与上游同步）

本 mod 自带 Custom Songs Mod，上游是 `~/Scraps/vividstasis_re/vsmlmods/vsCSM`，基于 `8eb0be4`（3.4.1 之后），并同步了 Chart Resources 与热重载。同步范围包括：

- `codes/`：`CustomSongs`、`CustomSongsGmk`、`Utils`、`CalculateGimmick`、`ModOUTPUT`、`parseCustomSongData`、`get_song_info_from_chart`
- `codepatches/csm/`：CSM 的全部补丁片段
- `codes/` 中的 `csm_chart_source` 与 `csm_reload` 与独立版 CSM 共用同一实现。主菜单的 **Reload Custom Songs** 无需重启游戏即可重新读取本地谱库。
- `fonts/`：`fnt_monacovs` / `fnt_phosphor` / `fnt_rateimg` / `fnt_phosphor_2a`（含希腊字母与替代字体）

已对齐的上游 3.4.x 行为：`load_text_mods(path, diff)` 签名与 `GLOBAL.vsm` 回退、`!obj` 时重建 gimmick 对象、note 第五列 `modExtra`、`parse_extra_value` 的字符串键语义、`jacket_animated` 动图封面、CustomStat 按实际 `.vsm`/`GLOBAL.vsm` 做缓存哈希、去掉每次开局写 `Gimmick_OutPut/` 的 dump。

VSOL 保留的差异都是刻意的：双根扫描（存档区 + `program_directory`）、`chart_path` / `chart_load_dir` 分离、`vs_online_is_custom()` 分流、成绩隔离、null/路径安全与日志。

本 mod 内置 Windows VFS 图片解码器，不分发 Reaver Engine。用支持 CSM VFS 的 **Reaver Engine** 替换 **6.2.2.2 [F3D3B703]** 的原版音频扩展后，本地自制谱可使用「Custom」引擎。Reaver 只需一个 DLL，不需要附加 GML。没有兼容的 Reaver 时，自制谱使用 GameMaker 音频，不修改设置。若旧版 CSM 把设置改为 GameMaker 音频，请在 Audio Engine 中手动选回「Custom」。

## 谱面下载管理器（首页「Chart Downloader」）

首页 **Worldcross Play** 下面新增 **Chart Downloader** 入口，打开一个对接 vs-server-go 的**下载管理器**，双页签：

**Web 页签（默认）— 对接线上目录**
- 浏览服务器曲库目录：`/api/v1/songs` 每页 100 首，`←/→` 或 `PgUp/PgDn` 翻页，显示总数。
- **搜索**：`Tab` 进入搜索（输入任意关键字后 `Enter` 提交，走 `?q=`），`Esc/Tab` 退出。
- **筛选**：`F` 循环 **全部 / 未下载 / 已下载 / 可更新** 四种过滤（“已下载”只算本 mod 记录的下载）。
- **新旧检测**：选中谱自动做 sha256 差分；行前标记：
  `.`=未下载，`D`=已下载（有记录），`U`=可更新，`L`=本地同名谱（无下载记录，**受保护不会被覆盖**）；
  `K` = 整页检查。无记录但内容与服务器一致的本地谱会被自动补记（兼容历史下载），内容不一致的会被保护。
- **下载/更新**：`Enter` 下载/更新（只拉改动文件）；`G` = 整页批量更新所有「可更新」的谱（只动有记录的下载）。
- **重载**：`R` 重新拉目录并刷新本地状态。

### 独立剧情

安装 Custom Episodes VFS 后，从主菜单打开 **Chart Downloader**，按 **5** 切换到 **STORY**。按 Tab 搜索标题、作者、标签或剧情 ID，按回车查找，再按回车阅读。在网站工作室的“我的剧情”上传 ZIP 后，作者可直接用 `id:example_station` 这样的搜索词测试未发布的剧集。剧集只在内存中挂载。阅读结束或从暂停菜单退出后回到原列表。脚本调用方法见 [Standalone story episodes](tools/live_audio/scripted-play.md#standalone-story-episodes)。

剧情无需切换音频引擎。含图片的剧集需要 `csm_vfs_image.dll`，加密播放需要 `vsol_archive.dll`。

### 谱面 Download Play

在首页 Chart Downloader 的线上谱面详情选择 **DLPlay**。开打前的面板会淡入，并显示歌曲、曲师、谱师及可选难度。每个难度旁会显示账号在该谱面版本的最佳成绩。你可以在此调整游戏选项，包括 Autoplay。选 **BEGIN SONG** 后，游戏把整个歌曲目录载入内存，保留原有相对路径。开场和结算沿用普通选曲流程。普通谱面可在结算后选择安装。受保护谱面只能在线加载，需要将随包提供的 vsol_archive.dll 放在游戏程序旁。

在 Worldcross Play 房间，主持人可以从现有的 **Downloader** 打开已发布歌曲的详情，选择难度并按 **DLPlay**，将它设为下一首。房间锁定服务器上的歌曲版本，但每位玩家仍可自行选择难度。本地文件符合房间版本时直接游玩；文件缺失或版本不符时，可以选择 **Download Play**，不改动曲库。每场只接受当前歌曲和所选难度的就绪状态。请让房间里的所有玩家更新 VS Online 客户端。

更新已安装的服务器歌曲时，客户端先验证新文件，再替换曲库中的文件。检测到本地修改或新增文件时，会把原文件保存在 `Custom Songs/.vsolbak/` 下并提示玩家。对于未记录原始文件哈希的旧安装，凡是会被替换或移除的本地文件都会备份。客户端不会改动手动安装且未追踪的歌曲目录。

Download Play 需要启用 **Custom** 音频引擎，并安装支持音频 VFS 的 Reaver DLL。选择 GameMaker 音频时，DLPlay 不可用。Download Play 用内置的 Windows 图片解码器从内存读取曲绘和 gimmick 图片。解码器缺失时，DLPlay 不可用。需要读取歌曲文件的 gimmick 模组请参阅 [Download Play 技术说明](tools/live_audio/README.md)。

## 下载记录 / 如何辨别谱的来源

- 每首**下载/更新成功**的谱，都会在自身目录写下标记 **`Custom Songs/<chartId>/.vs_download.json`**（含服务器 songId、首次下载时间、最近更新时间）。
- 全局下载流水另存于 **`working_directory/vsonline.downloads.json`**（每谱一条历史，200 条封顶）。
  > `working_directory` = 游戏的数据/存档目录（Windows 下为 `%LOCALAPPDATA%\VIVIDSTASIS\`，不是 Steam 安装目录）；
  > 官方存档 `profile`、`highscore_table`、`custom_profile`、mod 配置 `vsonline`、`Custom Songs/` 都在这里。
- 因此区分极简单：**目录下有标记 = 本 mod 下载/更新过的谱**；**目录在但没有标记 = 本地本来就有**（自制/手动放入，只是 id 相同）→
  这类谱在 Web 列表显示 `L`、Local 页签显示 `L`，**永远不会被在线下载覆盖**（若参与者想用服务器版本替换，需先备份后自行删除本地目录）。
- 启动时的自动更新检查**只检查有记录的下载**，不会把“本地同名自制谱”误判为待更新。
- 本地页签行标：`D`=有下载记录，`L`=本地未记录。

## Local 页签 — 本地自制谱辅助（`V` 切换）

- 列出 `Custom Songs/` 里的本地谱（CSM 格式，含下载器下载的谱、手动放入的自制谱），行首标 `D`/`L`。
- `Tab` 本地搜索（曲名 / 曲师 / chart_id / 曲包）；`Enter` 跳转到选曲界面该曲位置（`o_songselect_main` 的 `force_song_select`）；`R` 重新扫描。

> 说明：下载文件直接落进 `Custom Songs/<chartId>/`（与 Custom Songs Mod 共享同一边），
> 谱要能在选曲里游玩需同时启用 [Custom Songs Mod](https://github.com/vivid-stasis-revival)。
> **选曲界面里的旧「Web Charts」虚拟曲包及其浏览器已移除**（M4 遗留：50 首/页、无筛选，
> 且每次下载会触发 CustomSongReader 全量重复加载）——Web 谱图只保留本下载管理器一套。


## Custom Courses — 自定义段位

按 **Tab** 打开搜索和排序菜单。输入段位标题或作者名，使用 **←/→** 切换日期（最新优先）、标题 A–Z 或 Z–A。按 **Enter** 应用。按 **Esc** 清空搜索并恢复默认排序，再按 **Enter** 应用。再次按 **Tab** 可放弃修改。关闭菜单后，**←/→** 切换详情页。

已发布段位在服务器上搜索；请使用支持该功能的服务器版本。本地段位和 Studio 草稿在游戏内筛选，草稿按标题搜索。

游戏内的已发布列表不显示服务器已判定不可玩的版本。若缺少本地谱面，可在游戏内下载。按 **W** 在网页中查看所选版本，按 **R** 打开最近一次完成的排名挑战的排行榜。修复或移除已发布段位请前往网页 Studio。

段位详情带有非空简介（`description`）时，简介会成为详情页的第 1 页，曲目列表从下一页开始；简介较长时按可用宽度自动换行并分页。

把原 Custom Courses Mod 的 JSON 文件放进**游戏安装目录**的 `Custom Courses/`。不需要安装原 mod，也不需要登录。
打开首页的 **Custom Courses**，按 **F5** 重新读取文件。开始段位时，详情区淡出，设置面板从右侧滑入。选择 **BEGIN SONG** 后才开始段位。段位固定各曲难度和血条规则。自定义段位不发放 Points 或 Battery，设置面板不提供 Boost Type。

每个文件是一个数组。每项包含 `course_id`、`name` 和 `songs`。曲目使用 `[chart_id, 难度编号]`，编号 0–3 对应 Opening、Middle、Finale、Encore/Backstage。可选 `description` 字段会作为简介显示在详情页。
VS Online 支持原版曲目、已安装的 CSM 曲目、普通与 Horizon 血条，以及 `hide_info`。找不到的曲目会跳过。找到曲目但未安装所选难度时，该段位不可开打。

自带样例位于 `Custom Courses/VS Online - Local Practice.json`。要修改样例，请先另存为新文件并改用新的 `course_id`。本地段位成绩只保留在当前游戏会话，不上传。

## 构建进度

| 里程碑 | 内容 | 状态 |
|---|---|---|
| M0 | 骨架 + bool 开关 + vsonline 配置读取 | ✅ |
| M1 | 大厅 WebSocket（原生 `network_socket_wss` / `ws`） | ✅ |
| M2 | REST 层 + 身份 + 凭据存储 + 成绩后缀隔离 + 排行榜/成就/好友 | ✅ |
| M3 | 大厅（REST + WS 中继 + 完整 UI 打桩 + 随机匹配 Shift+Paste） | ✅ |
| M4 | 谱面商店下载链路（REST + sha256 差分下载/更新）+ 头像 hash 回退 | ✅ |
| M5 | 首页 Chart Downloader 下载管理器（web 目录/搜索/筛选/新旧检测/整页批量更新 + Local 页签） | ✅ |
| M6 | 账号/游客策略（设置页 状态/登录/退出；游客禁止在线功能只可玩本地谱；启动自动刷新 token + 自动检查本地谱更新）、移除旧 Web Charts 曲包 | ✅ |
| M7 | 遗留收口：CSM 成绩上传、大厅进房同步、服务器 B40/Rating、黑名单、头像 URL、betterWP 吸收（Steam 全功能 / 自定义走服务器）、死代码清理 | ✅ |

REST 用 **`https://`**。大厅用原生 **`wss://`**（默认与 REST 同主机）。Cloudflare Tunnel 源站可以是 `http://localhost`，公网走 HTTPS/WSS。本地明文可写 `"ws": "ws://127.0.0.1:8226"`。旧配置里的 `"ws": "http://…"` 会当成明文 `ws://`，走 Tunnel 的话请删掉 `ws` 或改成 `wss://`。

## 安装（测试）

请使用支持 `codepatches.final.json` 和 `ExpectedMatches` 的 VSML-Cross。若加载器不复制 `raw/`，请将 `raw/ReplayModDependcies.dll`（v11，支持 VSR6 和资源校验）、`raw/replay_vfs.dll`、`raw/csm_vfs_image.dll` 和 `raw/vsol_archive.dll` 放入游戏安装目录。

1. 把本目录放入 `vsml/mods/` 下（路径 `vsml/mods/vs-online-mod/codepatches.json`）。升级时请移除旧版 mod 目录再复制。
2. 若要用 Custom 引擎游玩自制谱，安装与游戏版本匹配、支持 CSM VFS 的 Reaver DLL。移除旧版 `Reaver-Engine` 插件目录（包含附加 GML 的版本）。如果不用 Reaver，请恢复游戏的原版原生扩展。
3. 如果 `vsml/mods/` 中仍有旧的独立 `CSM-VFS-Image` 插件，请移除它。本 mod 已内置该组件。
4. 运行 `vividstasisModLoader.exe` 应用补丁。
5. 游戏设置 → VS Online → Custom Server 设为开启；确认存档目录存在 `vsonline` 文件。
