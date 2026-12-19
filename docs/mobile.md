# 手机 / 平板版（触控）

横屏触控操作 + Android 打包。代码：`src/core/touch_mode.gd`、`src/ui/touch_controls.gd`、`src/ui/touch_helper.gd`；测试：`tests/integration/touch_test.gd`；
截图：`production/qa/evidence/mobile/`（1280x720 与 2400x1080 / 19.5:9 各一套）。**没有真机可测**，下面凡标 "未真机验证" 的都只在桌面（鼠标代替手指 + 合成触摸事件）上验证过。

## 何时启用触控
`TouchMode.enabled()` 为真的条件（任一）：
- 命令行 `--touch`（桌面调试；此时鼠标左键当作 99 号手指，`godot --path . -- --touch`）；
- 设置 > 游戏 > 触控按键 = 开启；
- 设置为 自动（默认）且设备是手机 / 平板：`OS.has_feature("mobile")`（Android / iOS）或手机浏览器（`web_android` / `web_ios`），并且 `DisplayServer.is_touchscreen_available()`。带触屏的笔记本不会自动切换。

设置项（`user://settings.json`）：`touch_controls`（0 自动 / 1 开 / 2 关）、`touch_scale`（0.85 小 / 1.0 中 / 1.15 大）、`touch_opacity`（空闲透明度，默认 0.45）、`touch_left_hand`、`smart_cast`、`max_fps`、`vfx_quality`。

## 操作
布局（1280x720 设计尺寸，右手默认；设置 > 游戏 > 左手布局 可镜像）：右下角攻击键约 96px，Q W E R 约 72px（R 80px）沿弧线排在它周围，D / F / 回城 约 56px 在外圈；“+” 加点是技能键右上角的小徽标（点击区仍 >= 48）；顶部边缘一排半透明图标（暂停 / 聊天 / 指挥 / 商店 / 战绩 / 信号，靠右上角）；左下摇杆底盘约 140px。空闲时按键约 45% 不透明，按下 90%（设置 > 游戏 > 按键透明度 / 按键大小 小·中·大）。屏幕中央与左右下角之外的区域保持空白。

| 控件 | 行为 |
|---|---|
| 左侧浮动摇杆（左下区域按下即出现） | 移动：经摄像机把屏幕方向转成世界方向，走 `Arena.order_move`（同一套 `player.move_target`）。松手停步。 |
| 点地面 / 点敌人 | 与鼠标点击完全相同（`Arena.order_ground`）。点击在**松手时**才下达，所以拖动不会误下命令。 |
| 单指拖动空地 | **移动视角**（镜头脱离英雄，限制在地图内，平滑）。小地图的白框同步。镜头脱离后左侧出现 “回英雄” 按钮。 |
| 两指同时按空地 / “回英雄” / 双击头像 | 视角回到英雄。 |
| 🔒/🔓 视角锁（小地图下方） | 锁定 = 镜头始终跟随英雄、拖动无效；解锁（默认）= 可拖动。 |
| 攻击键（大） | 自动攻击最近的敌人（英雄优先，其次小兵 / 塔 / 野怪）；按住 = 目标死后自动换下一个；摇杆移动时以摇杆为先。 |
| 技能 Q W E R | 轻点 = 对自动目标释放（无目标则朝前）；按住拖动 = 瞄准（线 / 终点 / 范围圈预览，距离随拖动长度），松手释放。**取消**：开始拖动后右上方出现 ✕ 取消圈，手指拖进去（圈会高亮并震动）再松手 = 取消，不消耗冷却；拖回按钮上松手同样取消。召唤师技能同理。 |
| “取消” 键 | 正在引导（channel）技能时出现在攻击键左侧，点一下中断引导并返还冷却（`match_balance.json` `hero.cancel_cd_refund`，默认 50%）。 |
| 技能点 “+” | 可学习时出现在技能键右上，点一下加点。 |
| 召唤师技能、回城 | 闪现可拖动选方向；回城再点一次取消。 |
| 顶部一排 | 商店 / 信号 / 战绩 / 暂停 / 聊天 / 指挥地图。信号：点它再点地图或小地图。 |
| 快速购买卡片 | 平时不显示；钱够买下一件出装时在物品栏上方弹出（图标、名称、价格、简介），点一下购买（规则同按 1/2/3）。右上推荐装备格已移除，完整出装在商店里。 |
| 小地图（左上） | 点 = 走过去；长按 0.45 秒 = 标记信号。 |
| 长按任意按钮 | 显示说明（HudTip），不触发动作。 |
| 阵亡 | 只剩 商店 / 战绩 / 暂停 / 聊天 / 指挥 / 视角锁 与 “观战 ▶”；仍可拖动视角。 |

### 关闭 / 返回（所有浮层都能用触摸或 Esc / Android 返回键关掉）
- 指挥大地图：标题栏右侧 “✕ 关闭” 按钮、点地图外的暗处、M、Esc / 返回键。
- 聊天输入行：旁边的 ✕ 按钮、Esc / 返回键、发送后自动关闭。
- 商店 “关闭 (Esc)” 按钮、技能面板 / 查看装备 / BUFF 图鉴 的 ✕ 按钮；暂停菜单 “继续”；设置 “保存并关闭”；对话框的取消按钮。
- Esc / 返回键每次只关**一层**，顺序（`Hud.close_top_overlay()`）：设置（自己处理）> 暂停菜单 > 聊天行 > 固定的查看装备 > 指挥地图 > 战绩 > 商店 > 技能面板 > BUFF 图鉴 / 气泡 > 鼠标瞄准 > 正在引导的技能 > （都没有时）打开暂停菜单。大厅界面：Esc / 返回键 = 当前界面的返回（含联机菜单 / 房间）。

### 桌面端：视角与施法
- 视角：**鼠标中键拖动**，或按住 **Alt（可改键：`cam_drag`）+ 左键拖动**；设置 “镜头边缘滚动” 开启后鼠标贴窗口边缘移动视角；**Space（`center_cam`）** 或双击左下头像回到英雄；**Y（`cam_lock`）** 锁定 / 解锁视角。观战 / 阵亡时同样可用；联机客户端相同（视角纯本地）。
- 智能施法（设置 > 游戏，默认开 = 按键立即向鼠标位置释放）。关闭后：指向型技能（`at` 为 dir / point / target）按键先出现瞄准指示（线 + 落点圈 + 射程圈），**左键确认**，**右键 / Esc / 再按同一个键 / X（`cancel_cast`）取消**，取消不消耗冷却；自身型技能仍立即释放。
- 取消引导：`Unit.cancel_cast()`（X、停止键 S、没有别的浮层时的 Esc）。技能数据里没有单独的 “前摇”，引导（channel）是唯一的施法中状态；取消返还 `hero.cancel_cd_refund`（默认 0.5）的冷却。联机：客户端发送 `{"t":"cancel"}`，主机对其英雄执行 `cancel_cast()`。

所有触控目标的点击区 >= 48 单位（1280x720 设计尺寸；视觉可以更小），攻击键点击半径 56；在小屏物理设备上按 DPI 额外放大最多 1.3 倍（`TouchMode.scale()`）。

### 不重复触发
Godot 会把第一根手指再模拟成一次鼠标点击。`TouchControls._input` 自己做命中测试：起点落在我们的控件上的触摸，其模拟鼠标事件被吞掉（`set_input_as_handled`），所以按技能键不会同时“点地走路”，按商店键不会同时点到下面的 GUI。多指同时操作（摇杆 + 技能）因为不依赖鼠标模拟而正常。`touch_test.gd` 里去掉吞事件的代码会立刻失败（已验证）。

## 布局
- 触控模式下底部 HUD 精简：去掉技能条和大底板，只保留两个小球（生命 / 理智）、物品栏、小头像和细经验条，避免和触控键重复。
- 触控模式使用 `CONTENT_SCALE_ASPECT_EXPAND`：宽屏（19.5:9）不留黑边，视野更宽；原来 1280x720 的桌面 HUD 放在居中的 1280x720 框里（`Hud._frame`），触控键贴真实屏幕边缘。
- 刘海 / 系统栏：`TouchMode.safe_insets()`（`DisplayServer.get_display_safe_area`，仅移动 OS 生效）；触控键按安全边距内缩。
- 菜单：`MetaUI` 主题在触控模式下加大按钮 / 输入框 / 滑块 / 滚动条；`MetaButton` 最小 48x48；输入框设置了 `virtual_keyboard_type`（端口数字、IP 用 URL 键盘）；`TouchHelper` 在软键盘弹出时抬高被遮住的输入框所在层、清除触摸后残留的 hover、长按显示 `tooltip_text`。手机上隐藏 “退出”。
- Android 返回键 = Esc（`quit_on_go_back=false`；`TouchMode.is_cancel_key` 同时认 KEY_ESCAPE 和 KEY_BACK）。方向：`sensor_landscape`。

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
另有 `tests/integration/overlay_test.gd`（Esc / 返回键关闭顺序、取消施法、智能施法关闭时的瞄准、视角）。测试通过 `Input.parse_input_event` 发送合成 `InputEventScreenTouch / ScreenDrag`（含 Godot 自带的鼠标模拟），覆盖：摇杆移动、点地走路、攻击键伤害小兵、拖动 / 轻点 / 取消施法、加点、长按提示、回城、召唤师技能、快速购买卡片购买、战绩 / 信号 / 暂停、小地图点按与长按、双指并用、阵亡状态、安全区、菜单按钮与输入框尺寸。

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
