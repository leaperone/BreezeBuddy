# 小风扇

一只常驻 macOS 桌面右下角的 3D 小风扇桌宠。项目代号为 BreezeBuddy，应用显示名称就是「小风扇」。它使用 AppKit、SwiftUI、SceneKit 与 AVFoundation 原生实现，不依赖第三方运行库。

## 功能

- 昭和复古风格程序化 3D 风扇：四叶片、前后网罩、马达、立柱、按键底座、状态灯与气流粒子
- 物理转速：按时间积分，启动、降档和断电停转都有自然机械惯性
- 低 / 中 / 高三档风力
- 固定通用参数的左右摇头
- 真实老风扇白噪音无缝循环，三档映射固定音量，启停会缓慢渐入渐出
- 摇头时录音随风扇位置左右移动，并带有轻微离轴衰减和电机转速变化
- 更清晰的半透明叶片、更疏朗的经典网罩，以及更长、更密的风粒子
- 触控板双指捏合缩放，菜单栏也可选择小、标准、大、特大
- 一键 30 分钟定时，结束时发出两声提示音
- 单击或右键风扇打开玻璃质感控制浮窗
- 拖拽、边缘吸附、滚轮调档与触控板吸附反馈
- 菜单栏入口，支持显示、隐藏、恢复位置与退出
- `UserDefaults` 自动保存电源、档位、模式、声音与窗口位置
- `NSPanel` 跨 Spaces、Stage Manager 与全屏辅助显示
- 开机启动开关（应用放入 `/Applications` 后使用）
- 适配深浅色、减少动态效果、减少透明度与 VoiceOver

## 系统要求

- macOS 13 Ventura 或更高版本
- Apple Silicon Mac
- Swift 5.9+ / Xcode Command Line Tools

## 构建并运行

```bash
cd ~/CodingSpace/BreezeBuddy
chmod +x Scripts/*.sh
./Scripts/run.sh
```

生成的应用位于：

```text
dist/小风扇.app
```

安装到“应用程序”目录：

```bash
ditto dist/小风扇.app /Applications/小风扇.app
open /Applications/小风扇.app
```

> “开机启动”由 `SMAppService` 管理。应用应先放入 `/Applications`，第一次启用时 macOS 可能要求在“系统设置 → 通用 → 登录项”确认。

## 操作

| 操作 | 效果 |
|---|---|
| 单击 / 右键风扇 | 打开或关闭控制浮窗 |
| 拖动风扇 | 移动；靠近屏幕边缘时吸附 |
| 在风扇上滚动 | 升降档 |
| 在风扇上双指捏合 | 放大或缩小桌宠 |
| `Space` | 控制浮窗打开时切换电源 |
| `1`–`3` | 选择档位 |
| `O` | 切换摇头 |
| `N` | 切换白噪音 |
| `+` / `-` | 控制浮窗打开时调整桌宠大小 |
| `Esc` | 关闭控制浮窗 |

## 代码结构

```text
Sources/BreezeBuddy/
├── main.swift          # Agent app 入口
├── AppDelegate.swift   # 桌宠/控制面板窗口、菜单栏、多屏与拖拽
├── FanState.swift      # 状态、档位、定时器、持久化、登录项
├── FanScene.swift      # 程序化 SceneKit 3D 模型与物理动画
├── FanViews.swift      # SwiftUI 桌宠交互层与控制浮窗
└── NoiseEngine.swift   # AVAudioEngine 程序化噪音与风扇声
```

## 打包说明

`Scripts/build-app.sh` 会：

1. 用 `swiftc` 编译 Release 可执行文件；
2. 生成完整 `.app` 目录和 `Info.plist`；
3. 程序化生成多尺寸 `.icns` 图标；
4. 本地使用 ad-hoc 签名；Release 工作流会在组织签名凭据可用时自动执行 Developer ID 签名与 Apple notarization；
5. 生成 DMG、ZIP 与 `SHA256SUMS`，由 GitHub Actions 发布。

若要分发给其他用户，需要用 Developer ID Application 证书重新签名，并完成 Apple notarization。

## 隐私

- 运行时不联网；
- 不录音，也不申请麦克风权限；
- 风扇循环和档位机械开关声随应用打包，来源与授权信息见 `Resources/Audio/LICENSES.md`；
- 设置仅保存在本机 `UserDefaults`。
