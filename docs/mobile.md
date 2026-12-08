# 手机 / 平板版（触控）

横屏触控操作 + Android 打包。代码：`src/core/touch_mode.gd`、`src/ui/touch_controls.gd`、`src/ui/touch_helper.gd`；测试：`tests/integration/touch_test.gd`；
截图：`production/qa/evidence/mobile/`（1280x720 与 2400x1080 / 19.5:9 各一套）。**没有真机可测**，下面凡标 "未真机验证" 的都只在桌面（鼠标代替手指 + 合成触摸事件）上验证过。

## 何时启用触控
`TouchMode.enabled()` 为真的条件（任一）：
- 命令行 `--touch`（桌面调试；此时鼠标左键当作 99 号手指，`godot --path . -- --touch`）；
- 设置 > 游戏 > 触控按键 = 开启；
- 设置为 自动（默认）且设备是手机 / 平板：`OS.has_feature("mobile")`（Android / iOS）或手机浏览器（`web_android` / `web_ios`），并且 `DisplayServer.is_touchscreen_available()`。带触屏的笔记本不会自动切换。

设置项（`user://settings.json`）：`touch_controls`（0 自动 / 1 开 / 2 关）、`touch_scale`（0.6–1.6）、`touch_opacity`、`max_fps`、`vfx_quality`。

## 操作
| 控件 | 行为 |
|---|---|
| 左侧浮动摇杆（左下区域按下即出现） | 移动：经摄像机把屏幕方向转成世界方向，走 `Arena.order_move`（同一套 `player.move_target`）。松手停步。 |
| 点地面 / 点敌人 | 与鼠标点击完全相同（`Arena.order_ground`）。 |
| 攻击键（大） | 自动攻击最近的敌人（英雄优先，其次小兵 / 塔 / 野怪）；按住 = 目标死后自动换下一个；摇杆移动时以摇杆为先。 |
| 技能 Q W E R | 轻点 = 对自动目标释放（无目标则朝前）；按住拖动 = 瞄准（线 / 终点 / 范围圈预览，距离随拖动长度），松手释放；拖回按钮 = 取消。环形冷却 + 秒数 + 等级点。 |
| 技能点 “+” | 可学习时出现在技能键右上，点一下加点。 |
| 召唤师技能、回城 | 闪现可拖动选方向；回城再点一次取消。 |
| 顶部一排 | 商店 / 信号 / 战绩（左），暂停 / 聊天 / 指挥地图（右）。信号：点它再点地图或小地图。 |
| 右上推荐装备格 | 点一下购买（需在泉水 / 基地，规则同按 1/2/3）。 |
| 小地图（左上） | 点 = 走过去；长按 0.45 秒 = 标记信号。 |
| 长按任意按钮 / 推荐格 | 显示说明（HudTip），不触发动作。 |
| 阵亡 | 只剩 商店 / 战绩 / 暂停 / 聊天 / 指挥 与 “观战 ▶”。 |

所有触控目标 >= 48 单位（1280x720 设计尺寸），攻击键半径 56；在小屏物理设备上按 DPI 额外放大最多 1.3 倍（`TouchMode.scale()`）。

### 不重复触发
Godot 会把第一根手指再模拟成一次鼠标点击。`TouchControls._input` 自己做命中测试：起点落在我们的控件上的触摸，其模拟鼠标事件被吞掉（`set_input_as_handled`），所以按技能键不会同时“点地走路”，按商店键不会同时点到下面的 GUI。多指同时操作（摇杆 + 技能）因为不依赖鼠标模拟而正常。`touch_test.gd` 里去掉吞事件的代码会立刻失败（已验证）。

## 布局
- 触控模式使用 `CONTENT_SCALE_ASPECT_EXPAND`：宽屏（19.5:9）不留黑边，视野更宽；原来 1280x720 的桌面 HUD 放在居中的 1280x720 框里（`Hud._frame`），触控键贴真实屏幕边缘。
- 刘海 / 系统栏：`TouchMode.safe_insets()`（`DisplayServer.get_display_safe_area`，仅移动 OS 生效）；触控键按安全边距内缩。
- 菜单：`MetaUI` 主题在触控模式下加大按钮 / 输入框 / 滑块 / 滚动条；`MetaButton` 最小 48x48；输入框设置了 `virtual_keyboard_type`（端口数字、IP 用 URL 键盘）；`TouchHelper` 在软键盘弹出时抬高被遮住的输入框所在层、清除触摸后残留的 hover、长按显示 `tooltip_text`。手机上隐藏 “退出”。
- Android 返回键 = Esc（`quit_on_go_back=false`，打开暂停菜单）。方向：`sensor_landscape`。

## 性能模式
- 移动 OS 上 `vfx_quality` 默认 0（低）；粒子数 × `Settings.vfx_scale()`（0.35 / 0.7 / 1.0）；低品质无动态闪光灯、无技能区域点光源、关闭 glow。
- HUD 理智后处理全屏着色器只在理智低时才绘制（所有平台）。
- 帧率上限：设置 > 画面 > 帧率上限（自动 = 移动端 60，桌面不限）。
- 太阳光本来就没有开阴影。

## 联机
与桌面相同（房间码 / IP 直连）。触控只改 `player.move_target / attack_target`、`cast_skill`、`start_recall` 等，`ClientArena` 照常把它们变成网络指令。注意：移动网络（运营商 NAT）下房间码的 UDP 打洞可能失败，见 `docs/netplay.md`。**未真机验证。**

## 测试
```
timeout 300 $G --headless --path . --script res://tests/integration/touch_test.gd -- --touch
xvfb-run -a -s "-screen 0 1280x720x24"  timeout 300 $G --rendering-driver opengl3 --path . --script res://tests/integration/touch_test.gd -- --touch --shots=production/qa/evidence/mobile
xvfb-run -a -s "-screen 0 2400x1080x24" timeout 500 $G --rendering-driver opengl3 --path . --script res://tests/integration/touch_test.gd -- --touch --shots=production/qa/evidence/mobile --size=2400x1080
```
测试通过 `Input.parse_input_event` 发送合成 `InputEventScreenTouch / ScreenDrag`（含 Godot 自带的鼠标模拟），覆盖：摇杆移动、点地走路、攻击键伤害小兵、拖动 / 轻点 / 取消施法、加点、长按提示、回城、召唤师技能、推荐装备购买、战绩 / 信号 / 暂停、小地图点按与长按、双指并用、阵亡状态、安全区、菜单按钮与输入框尺寸。

## Android 打包（APK）
状态：**已在本环境导出一个可校验的 debug 签名 arm64 APK**（`build/android/MoWangCheng.apk`，64.9 MB，包名 `com.demoncastle.moba`，`aapt` / `apksigner verify` 通过，v2/v3 签名，仅 arm64-v8a，权限 INTERNET + 网络状态，`sensorLandscape`）。**从未在真机 / 模拟器上安装运行过。** `build/` 已被 git 忽略，APK 不进仓库。

本环境如何做到的（沙箱代理拦截 dl.google.com，所以没有官方 SDK）：
1. 模板：`https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz` 经代理可下载（约 1.3 GB）。把其中 `android_*` 与 `web_*` 解压到 `~/.local/share/godot/export_templates/4.7.2.stable/`。
2. SDK：用 Ubuntu 自带包 `apksigner zipalign aapt adb` 拼出一个最小 SDK 目录 `/opt/android-sdk/{platform-tools/adb, build-tools/35.0.1/{apksigner,zipalign,aapt}}`（符号链接）。预置模板 APK 方式（`gradle_build/use_gradle_build=false`）不需要 Gradle / maven.google.com / NDK。
3. 编辑器设置 `~/.config/godot/editor_settings-4.7.tres`：`export/android/android_sdk_path`、`java_sdk_path`（JDK 21）、`debug_keystore`（`keytool -genkeypair ... -alias androiddebugkey`，密码 android）。
4. 预设在本地 `export_presets.cfg` 的 `Android`（preset.4）；该文件被 .gitignore 忽略，所以仓库里提交了同内容的 `tools/export_presets.android.cfg`（只含 Android 预设，CI 把它复制成 `export_presets.cfg`；本地也可以把其中内容追加到自己的 export_presets.cfg）。导出：
```
godot --headless --path . --export-debug Android build/android/MoWangCheng.apk
```
自己的机器上按官方方式装 Android SDK（`sdkmanager "platform-tools" "build-tools;35.0.1" "platforms;android-35"`）+ JDK 17，在 编辑器 > 编辑器设置 > 导出 > Android 填好 SDK / JDK / debug keystore，装好 4.7.2 导出模板即可。安装：`adb install -r build/android/MoWangCheng.apk`。

正式发布：生成 release keystore，导出预设里填 Release 密钥库，或设置环境变量 `GODOT_ANDROID_KEYSTORE_RELEASE_PATH / _USER / _PASSWORD`，然后用 `--export-release`（Google Play 需要 AAB：把 `gradle_build/use_gradle_build=true` 与 `gradle_build/export_format=1`，需要 Gradle 与可访问 maven.google.com 的网络）。

### GitHub Actions
`.github/workflows/android.yml`：手动触发（Actions 页 Run workflow）或推 `v*` 标签，下载 Godot 4.7.2 与模板，安装 Android SDK，生成 debug keystore，`--export-debug`，`apksigner verify`，并把 APK 作为构建产物（Artifacts: MoWangCheng-android）上传。**该工作流未能在此运行（没有 Actions 环境），属于未验证。**

## Web 版（手机浏览器）
Web 模板可取得，`export_presets.cfg` 的 `Web` 预设（单线程，`thread_support=false`）已在本环境成功导出到 `build/web/`（`index.pck` 约 37 MB）。浏览器里的手机会被识别为 `web_android` / `web_ios` 并自动启用触控；未在浏览器里实际运行过。需要 HTTPS 或 localhost 托管；网页版没有 UDP / ENet（浏览器限制），联机对战在网页版不可用（单机 / 练习可玩）。

## iOS
无法在此构建：需要 macOS + Xcode + Apple 开发者账号。代码层面没有 iOS 专用逻辑（`OS.has_feature("mobile")` 同样适用）；在 Mac 上用 Godot 4.7.2 的 iOS 导出预设导出 Xcode 工程再签名即可，同样未验证。
