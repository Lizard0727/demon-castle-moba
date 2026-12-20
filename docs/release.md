# 发版步骤

这份是现在实际在用的手动发版流程（v0.12.0、v0.12.1 都是这样发的），加上两处新做法：清单只写这次真的打了包的平台；安装包可以放在 GitHub Release 的附件里。
相关代码和说明：`tools/make_version_json.py`、`src/core/updater.gd`、`docs/updates.md`。

## 先说两件事
- **只写打了包的平台。** 清单 `version.json` 的 `files` 里没有某个平台时，那个平台的游戏不弹更新提示、主菜单没有红点，更新页只写一行「此平台暂未提供新版。」。以前 `make_version_json.py` 总是把四个平台都写进去，所以 macOS、Android 玩家一直被提示下载，下载到的还是 v0.6.0 旧包。现在用 `--platforms` 说明这次打了哪几个平台。
- **安装包放 Release 附件。** `downloads` 分支里单个文件上限 100 MiB，Windows 包已经约 90 MiB。Release 附件单个文件上限 2 GiB。做法是：安装包上传为 Release 附件，清单里的地址写成附件的完整网址，`version.json` 仍然放在 `downloads` 分支根目录（游戏读清单的地址不变）。完整网址从一开始就支持（`Updater.file_url`：以 http:// 或 https:// 开头就直接用，否则拼在 `update_config.json` 的 `download_base` 后面），所以已经装在玩家电脑上的旧版本也能照常下载。

## 步骤

1. **合并、测试。** 所有改动合到发版分支，`tools/lint.sh` 不报解析错误，`GODOT=<godot> python3 tools/run_tests.py --fast` 全过（主持人统一跑）。CI 要是绿的。
2. **升版本号。** 改 `assets/data/version.json`：`version` 改成新版本号，`build` 加 1（游戏只比较 `build`）。提交。
3. **导出。** 导出模板放在 `~/.local/share/godot/export_templates/4.7.2.stable/`，`export_presets.cfg` 放在仓库根目录（不进仓库，见 .gitignore；要排除 tools、tests、docs 等目录）。例：
   ```
   godot --headless --path . --export-release "Windows Desktop" build/win/MoWangCheng.exe
   godot --headless --path . --export-release "Linux" build/linux/MoWangCheng.x86_64
   ```
   预设名以你本机 `export_presets.cfg` 里的 `name=` 为准。Android 见 `docs/mobile.md`；macOS 需要 macOS 导出模板。
4. **打包、记 sha256。** 压成 `MoWangCheng-windows.zip`（里面要有 `MoWangCheng.exe`）、`MoWangCheng-linux.zip`（里面要有 `MoWangCheng.x86_64`），放进同一个目录，例如 `dist/`。自动更新会在压缩包里找这两个文件名。用 xvfb 启动一次 Linux 包，标题左下角显示的版本要对。`sha256sum dist/*` 记下来。
5. **建 Release，上传附件（新）。** 标签用 `v<版本号>`，例如 `v0.12.3`：
   ```
   gh release create v0.12.3 dist/MoWangCheng-windows.zip dist/MoWangCheng-linux.zip --title "v0.12.3" --notes-file notes.txt
   ```
   附件地址是 `https://github.com/Lizard0727/demon-castle-moba/releases/download/v0.12.3/<文件名>`。上传后用浏览器或 `curl -sIL <地址>` 确认能下载、大小对。
6. **写清单。** `notes.txt` 写中文更新说明。只列这次打了包的平台：
   ```
   python3 tools/make_version_json.py --notes notes.txt --dist dist \
       --platforms windows,linux \
       --release-base https://github.com/Lizard0727/demon-castle-moba/releases/download/v0.12.3/ \
       --history history.json --out version.json
   ```
   - `--platforms`：这次打了哪几个平台。不写时取 `--dist` 里有的；两个都不给时四个都写，并打印警告。列了某平台但 `--dist` 里没有它的文件，会直接报错。
   - `--release-base`：Release 附件的网址前缀，清单里的地址就写成完整网址。不用 Release 时去掉这一项，地址照旧是文件名（拼 `download_base`）。
   - 单个平台也可以用 `--windows-url`、`--linux-url` 等直接给完整网址。
   - `--dist` 会把大小和 sha256 写进清单，游戏下载后会核对。
   - 输出里 `platforms` 那一项要和这次打的包一致。
7. **推送。** 用户说可以发布以后：
   - `main` 快进到发版提交并推送（Cloudflare 会从 `main` 重建中继）。
   - `downloads` 分支：`git fetch --depth 1 origin downloads`，把新的 `version.json` 放到根目录。安装包已经放在 Release 时，`downloads` 分支不再放新的压缩包（旧压缩包可以先留着，等确认没有清单再指向它们后再删）。提交、推送。
8. **核对线上。** 读 `https://raw.githubusercontent.com/Lizard0727/demon-castle-moba/downloads/version.json`：版本、build、`files` 里的平台和地址都对；按清单地址下载一次，sha256 和第 4 步一致。
9. **记录。** 在本次维护的测试报告里写一行：版本、build、`main` 提交、`downloads` 提交、各平台包的大小和 sha256、清单列了哪些平台。

## 关于 macOS、Android
- 现在线上清单里这两个平台指向的是 v0.6.0 旧包。下一次发版用 `--platforms windows,linux`，清单里就不再有它们。
- 新版游戏（含这次改动）在没有本平台文件时不提示。已经装着 v0.6.0 的玩家用的是 v0.6.0 自己的更新代码，它看到没有本平台文件时会怎样，这里没法核对（仓库历史只有一次提交）。按现在的代码，更新页在没有文件时会写「此平台暂无下载文件。」，不会再下载到旧包。
- 等装好 Android SDK/JDK 和 macOS 导出模板、重新打了这两个平台的包，再把它们加进 `--platforms`。
