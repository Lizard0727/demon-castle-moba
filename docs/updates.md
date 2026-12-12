# 游戏内更新提示

代码：`src/core/updater.gd`（检查 / 下载 / 解压 / 替换脚本）、`src/meta/widgets/update_dialog.gd`（弹窗）、`MetaFlow._on_update_found`；
数据：`assets/data/version.json`（本机版本 `{version, build}`，主菜单左下角显示）、`assets/data/update_config.json`（清单 URL、下载前缀、超时、检查间隔 1800 秒）。
测试：`tests/integration/update_test.gd`（本地 python http.server 桩 + 静默 TCP 服务器测超时），截图 `production/qa/evidence/update/`。

## 流程
- 启动进入主菜单时检查一次；之后每次回到主菜单最多每 30 分钟检查一次。无头 / `--script` 运行与 `--no-update-check` 不检查。
- 清单（`downloads` 分支根目录 `version.json`）：`{version, build, notes, force, files:{windows,macos,linux,android}}`，文件值为相对 `download_base` 的名字或完整 URL。生成：`python3 tools/make_version_json.py --notes notes.txt`（示例见 `tools/examples/`）。升版本时递增 `assets/data/version.json` 的 `build`。
- 清单可选带 `mails` 数组（公告 / 奖励邮件，进玩家信箱）：`python3 tools/make_version_json.py --notes notes.txt --mails mails.json`；规则、白名单、安全限制见 `docs/mailbox.md`。
- 只比较数字 `build`。离线 / 超时 / 404 / 坏 JSON 全部静默。`skipped_build`（settings.json）记住 跳过此版本；`force:true` 无视跳过，弹窗只有 立即更新。
- 立即更新：Android 用 `OS.shell_open` 打开 apk 链接；桌面端 HTTPRequest 下载 zip 到 `user://updates/`（进度条，校验 zip），然后
  - Windows / Linux 导出版且安装目录可写：解压到 `stage/`，写 `apply_update.cmd|sh`，游戏退出，脚本等待旧进程退出 -> 覆盖 exe -> 重新启动；
  - 其他情况（macOS .app、只读目录、编辑器运行）：在文件管理器中显示 zip 并提示手动解压替换；
  - 任何下载错误：用 `OS.shell_open` 打开原始 URL。
- 未验证：Windows 批处理与 macOS 路径、真实 GitHub raw 的大文件下载、Android 安装。
