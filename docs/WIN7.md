# Endgros Windows 7 兼容说明

Endgros 的 Win7 支持来自 **Godot 4.7.2 官方的 Windows 7 best-effort 支持**（官方系统需求页至今仍列 Windows 7 为最低操作系统）。因此本 Win7 版与 Win10/11 版**是同一个工程、同一份代码导出**，玩法、判定、谱面、章节、存档全部 100% 一致，没有任何删减。

## 与 Win10 版唯一的差别

| 项目 | Win10 版（旧 endgros.exe） | Win7 版（新 endgros.exe） |
|---|---|---|
| 渲染器 | Compatibility（OpenGL 3.3） | 相同 |
| CPU 架构 | x86_64 | **x86_32（32 位）** |
| 可运行系统 | Windows 10/11 | Windows 7 / 8 / 8.1 / 10 / 11（32 与 64 位均可） |

- 渲染器工程本来就是 `gl_compatibility`，这是 Win7 上唯一受推荐的渲染方法（Win7 的 Vulkan 驱动有无法修复的内存泄漏）。
- 32 位 exe 在 64 位系统上同样正常运行，所以一份 exe 通吃全部 Windows。

## Win7 运行要求

1. **Windows 7 SP1**（装了 SP1；Win8/8.1/10/11 不用管这些）。
2. **显卡驱动支持 OpenGL 3.3**。绝大多数 2010 年后的显卡都支持（Intel HD 2000/Ivy Bridge 起、NVIDIA 400 系起、AMD HD 5000 系起）。
3. 无需安装任何运行库，exe 自包含。

### 如果启动报 "your video driver does not support OpenGL 3.3"

说明显卡太老（例如 Intel 965/GMA 之类）。两个办法：

1. **mesa-dist-win 兜底**（软件渲染，能玩但慢）：
   - 下载 https://github.com/pal1000/mesa-dist-win/releases
   - 把 `x64`（或 `x86`）目录里的 `opengl32.dll` 复制到 `endgros.exe` 旁边即可，不会污染系统。
2. 或者换用支持 GL3.3 的机器。

## 已知差异 / 注意

- 32 位进程内存上限约 4GB；Endgros 是 2D 音游，实际占用远低于此，无影响。
- Windows 7 已于 2020 年停止官方安全更新，上网环境请自行注意；游戏本体不含联网功能（在线曲库走 HTTPS）。
- 存档位置：`%APPDATA%\Godot\app_userdata\Endgros`，与架构无关，Win10 版和 Win7 版共用同一目录（同一台机器互拷存档直接生效）。

## 构建方式（开发者）

- `export_presets.cfg` 中 Windows Desktop 预设 `binary_format/architecture="x86_32"`。
- 导出模板需包含 `windows_release_x86_32.exe`（Godot 4.7.2 export templates）。
- 渲染方法：`project.godot` → `renderer/rendering_method="gl_compatibility"`（已有）。
