# VS Online 内置 ReplayMod 2

ReplayMod 2 按原始判定帧录制和回放 vivid/stasis。核心接口使用持续追加的帧序列。文件读写与实时观战是两个可选适配器。

## 适用环境

- 游戏：vivid/stasis 6.2.2.2（Windows）。
- 加载器：支持 `codepatches.final.json` 和 `ExpectedMatches` 的 VSML-Cross。
- 核心 API：3。文件格式：VSR4。观战消息协议：3。支持血条参数完整的 Core 2 回放。

请移除所有独立版 ReplayMod。使用 VS Online 的补丁和 `raw/` 下的 DLL。[安装说明](../../README.md)

## 使用

### 录制

正常进入歌曲并游玩即可自动录制，不需要手动开关。自动播放、编辑器预览、VS Online 段位、盲选 Download Play 和锦标赛对局不录制。

正常打完或血条耗尽失败时，回放会自动保存。中途退出、快捷重开不保存。保存成功或失败时，结算页面底部会显示一条提示。

回放文件保存在：

```text
%LOCALAPPDATA%\VIVIDSTASIS\Replays\<chart_id>.<难度>.<玩家名>.<YY-MM-DD HH-MM-SS>.vsr
```

文件名带保存时的本地日期时间，不会覆盖已有回放。同一秒内重名时自动追加 `_2`、`_3` 等后缀。Windows 文件名不能包含冒号，时间部分用 `-` 分隔。

### 回放

1. 主菜单进入 `Replay` 房间。
2. 点击 `Select a replay file` 选择 `.vsr` 文件。
3. 如果回放已加密，点击 `Select a Key` 选择对应私钥。
4. 点击 `PLAY REPLAY` 开始播放。房间内按 `ESC` 返回，按 `Enter` 可直接播放。

回放结束时直接返回回放房间，不进入普通成绩结算。若判定不一致，请查看日志中的 `Replay divergence`。

### Download Play

本地有匹配的谱面和修饰文件时，直接播放。否则可选择 **DOWNLOAD & PLAY**。游戏使用当前登录的账号请求原版本，下载时按 Esc 取消。原版本不可用时不会改用新版。此操作不安装歌曲，也不提交成绩。

### 加密保存

在 `System Options` 的 `Replays` 分类中：

- `Encrypt Replays`：开启或关闭保存加密。
- `Replay Public Key`：选择用于加密的 RSA 公钥文件。

启用加密后，保存失败不会自动写出明文。播放加密回放前，请在回放房间中选择对应的私钥。

## 接口与验证

- [API.md](API.md)：逐帧采集、追加、回放与结果核对。
- [FORMAT.md](FORMAT.md)：VSR4 文件适配器。
- [STREAM.md](STREAM.md)：观战消息、缓冲与历史补发。当前版本不发送观战数据。
- [NOTES.md](NOTES.md)：构建、回归测试和离线 Go 工具。

课程按单曲录制，保留开局血量。支持 COURSE、Horizon、Apocalypse、VS Online 自定义血条及 HEXIMA 的定时回血。请先退出课程再播放。旧版 Core 2 缺少 Horizon、Apocalypse 和 HEXIMA 的血条参数，无法播放这些记录。回放不会逐像素重现画面。
