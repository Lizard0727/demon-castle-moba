# 游戏内更新提示

代码：`src/core/updater.gd`（检查 / 下载 / 解压 / 替换脚本）、`src/meta/screens/update_screen.gd`（更新界面 `MetaUpdateScreen`，取代旧弹窗）、`MetaFlow.open_update / _on_update_found`；
数据：`assets/data/version.json`（本机版本 `{version, build}`，主菜单左下角显示）、`assets/data/update_config.json`（清单 URL、下载前缀、超时、检查间隔 1800 秒）。
测试：`tests/integration/update_test.gd`（本地 python http.server 桩 + 静默 TCP 服务器测超时），截图 `production/qa/evidence/update/`。

## 流程
- 启动进入主菜单时检查一次；之后每次回到主菜单最多每 30 分钟检查一次。无头 / `--script` 运行与 `--no-update-check` 不检查。
- 清单（`downloads` 分支根目录 `version.json`）：`{version, build, notes, force, files:{windows,macos,linux,android}}`，文件值为相对 `download_base` 的名字或完整 URL（例如 GitHub Release 附件）。生成：`python3 tools/make_version_json.py --notes notes.txt --platforms windows,linux [--release-base <Release 附件网址前缀>]`（示例见 `tools/examples/`，完整发版步骤见 `docs/release.md`）。升版本时递增 `assets/data/version.json` 的 `build`。
- `files` 只写这次真的打了包的平台（`--platforms`）。本平台不在 `files` 里时：不弹更新、没有红点、强制更新也不弹（`Updater.should_prompt` / `has_platform_file`），更新页状态 `NO_PLATFORM`，只写一行「此平台暂未提供新版。」，设置 > 关于写「此平台暂未提供新版」。
- 清单可选带 `mails` 数组（公告 / 奖励邮件，进玩家信箱）：`python3 tools/make_version_json.py --notes notes.txt --mails mails.json`；规则、白名单、安全限制见 `docs/mailbox.md`。
- 只比较数字 `build`。离线 / 超时 / 404 / 坏 JSON 全部静默。`skipped_build`（settings.json）记住 跳过此版本；`force:true` 无视跳过，弹窗只有 立即更新。
- 立即更新：Android 用 `OS.shell_open` 打开 apk 链接；桌面端 HTTPRequest 下载 zip 到 `user://updates/`（进度条，校验 zip），然后
  - Windows / Linux 导出版且安装目录可写：解压到 `stage/`，写 `apply_update.cmd|sh`，游戏退出，脚本等待旧进程退出 -> 覆盖 exe -> 重新启动；
  - 其他情况（macOS .app、只读目录、编辑器运行）：在文件管理器中显示 zip 并提示手动解压替换；
  - 任何下载错误：用 `OS.shell_open` 打开原始 URL。
- 未验证：Windows 批处理与 macOS 路径、真实 GitHub raw 的大文件下载、Android 安装。

## 更新界面（`MetaUpdateScreen`）
入口：主菜单顶栏「更新」按钮（`Updater.has_update()` 时右上角红点，`MetaMainMenu.refresh_update_dot`）、设置 > 关于 > 打开更新界面、
启动检查发现新版本时自动打开（`MetaFlow._on_update_found` -> `open_update(info)`，同一界面同一套代码）。Esc / 返回 = 离开（下载中会取消）；
`force` 版本无返回 / 稍后 / 跳过。
- 状态 `S`：IDLE、CHECKING（转圈）、UP_TO_DATE、AVAILABLE、SKIPPED（可「取消跳过」）、DOWNLOADING、DONE、FAILED、CHECK_FAILED（离线等，显示错误）、NO_PLATFORM（有新 build 但没有本平台的包）。
- 左栏：当前 / 最新版本、上次检查时间、状态、进度条 + 已下载 / 总大小 + 速度 + 剩余时间、按钮（立即更新 / 取消下载 / 检查更新 / 稍后 / 跳过此版本，均 >= 44 px）、下载地址 + 复制链接（无法自更新的平台也能手动下载）。
  右栏：当前清单 `notes`（多行、可滚动）、`history` 历史版本说明、开关「启动时自动检查更新」（`auto_update_check`，默认开；关闭后只能手动检查）。
- 取消后按钮变「继续下载」、失败后「重试下载」：都是从头重新下载（未做断点续传）；失败仍打开原始 URL 作为备用。
- 清单可选字段：`sizes:{平台:字节}`、`sha256:{平台:hex}`（下载后校验，不符 -> 删除文件并失败）、`history:[{version,build,notes}]`（最多 8 条）。
  `tools/make_version_json.py --history history.json --dist <放 zip/apk 的目录>` 生成（均可选，旧清单照常工作）。
- Android：点 立即更新 先提示可能消耗移动数据（设置 `update_mobile_warn`，默认开；界面里可关），再点一次才用 `OS.shell_open` 打开 apk 链接（系统下载 / 安装）。
- `Updater` 静态状态：`latest`（最近一次清单）、`last_check_unix`、`last_error`；`forget_checks()` 供测试重置。
- 测试：`update_test.gd`（各状态、下载 / 取消 / 校验、Android 警告、菜单红点、Esc、设置关于）；截图 `production/qa/evidence/update/update_{idle,available,downloading,menu_dot}[_touch].jpg`。
