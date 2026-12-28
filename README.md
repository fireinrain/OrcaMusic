<p align="center">
  <img src="OrcaMusic/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" width="128" height="128" alt="OrcaMusic Icon" />
</p>

<h1 align="center">OrcaMusic</h1>

<p align="center">
  <strong>一款基于 Swift & SwiftUI 构建的现代 macOS 原生高颜值音乐播放器</strong><br>
  深度融合 macOS 设计规范，呈现极致 Apple Music 视觉质感、原生 SDK 官方直连、智能换源解灰、桌面悬浮歌词与极低能耗沉浸听歌体验。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Release-v0.4.8-0071e3?style=flat-square" alt="Version" />
  <img src="https://img.shields.io/badge/Platform-macOS%2014.0%2B-black?style=flat-square&logo=apple" alt="Platform" />
  <img src="https://img.shields.io/badge/Language-Swift%205%20%2F%206-F05138?style=flat-square&logo=swift" alt="Language" />
  <img src="https://img.shields.io/badge/Framework-SwiftUI%20%2F%20Observation-0071e3?style=flat-square" alt="Framework" />
  <img src="https://img.shields.io/badge/API-Native%20Swift%20SDK-brightgreen?style=flat-square" alt="API" />
  <img src="https://img.shields.io/badge/Backend-Zero%20Dependency-blue?style=flat-square" alt="Backend" />
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="License" />
</p>

<p align="center">
  🌐 <a href="https://github.com/fireinrain/OrcaMusic"><strong>官方网站</strong></a> · <a href="https://github.com/fireinrain/OrcaMusic/releases">下载最新版</a>
</p>

---

## 📖 项目简介

**OrcaMusic** 是一款专为 macOS 桌面平台打造的高颜值、高性能音乐流媒体与本地音乐管理客户端。应用采用全原生 **SwiftUI + Swift Concurrency + Observation** 架构编写，彻底告别 Electron 等混合技术方案的高内存占用与卡顿。

更进一步，本项目现已全面集成 **NeteaseCloudMusicAPI-Swift** 原生 SDK 与智能换源解灰引擎，**彻底移除了对外部 Node.js 本地服务的依赖**，客户端直接与网易云官方服务器高并发加密通信；同时支持 **VIP 歌曲 30s/45s 试听限制自动换源破解**、**PlayerBar 原生全音质自由切换 (SoundQualityType)**、**无爆音平滑换轨与音频自然交叉渐变 (Crossfade)**。

整体 UI 严格遵循 **macOS Human Interface Guidelines (HIG)**，高度还原 macOS 原生 **Apple Music** 的界面层次感与精致质感——包含原生窗口半透毛玻璃材质、梦幻城市夜景散景流光背景、自适应多色清新主题、悬浮胶囊播放条、**全功能桌面悬浮歌词系统**、**菜单栏状态栏迷你控制器**、**毫秒级 YRC 逐字卡拉OK歌词**、**歌词排版自定义系统**、**音频输出设备即时热切换**、**自建歌单管理**、**多语言国际化支持**、**可信原子自动更新**、全功能本地音频导入、离线无损下载管理以及完整的广播与播客电台系统。

---

## ![alt text](camera.macro.png) 程序截图

<table>
  <tr>
    <td><img width="500" alt="OrcaMusic 现在就听" src="docs/screenshots/home.jpg" /></td>
    <td><img width="500" alt="OrcaMusic 逐字歌词" src="docs/screenshots/lyrics.jpg" /></td>
  </tr>
  <tr>
    <td><img width="500" alt="OrcaMusic 私人 FM" src="docs/screenshots/fm.jpg" /></td>
    <td><img width="500" alt="OrcaMusic 歌单广场" src="docs/screenshots/plaza.jpg" /></td>
  </tr>
  <tr>
    <td><img width="500" alt="OrcaMusic 排行榜" src="docs/screenshots/charts.jpg" /></td>
    <td><img width="500" alt="OrcaMusic 电台" src="docs/screenshots/radio.jpg" /></td>
  </tr>
  <tr>
    <td><img width="500" alt="OrcaMusic 专辑墙" src="docs/screenshots/albums.jpg" /></td>
    <td><img width="500" alt="OrcaMusic 本地与下载" src="docs/screenshots/local.jpg" /></td>
  </tr>
  <tr>
    <td><img width="500" alt="OrcaMusic 音源与试听设置" src="docs/screenshots/source.jpg" /></td>
  </tr>
</table>













---

## ✨ 核心特性

### 1. ⚡️ 原生 Swift SDK 官方直连与智能换源解灰 (Native Direct Connect & VIP Unblock)
- **原生 EAPI / WeAPI 直连架构（零后台服务依赖）**：
  - 彻底摆脱以往必须在本地运行 Node.js 3000 端口服务 (`Binaryify/NeteaseCloudMusicApi`) 的繁琐配置；
  - 基于原生 Swift SDK（[NeteaseCloudMusicAPI-Swift](https://github.com/Lincb522/NeteaseCloudMusicAPI-Swift)）原生加密引擎直接与网易云服务器通信，低延迟、高并发、开箱即用。
- **VIP 试听突破与可配置音源管理**：
  - 内置音源匹配框架（默认集成 GD 音乐台，支持在设置中导入本地 `.js` 音源脚本或添加自定义 HTTP / 自建后端服务地址，并自由调整优先级与启停）；
  - 自动识别 VIP 歌曲试听片段（30 秒/45 秒限制）及无版权灰色歌曲，传入歌名、歌手与目标音质精准匹配；试听片段禁止写入流媒体磁盘缓存并展示 `试听 30s` 徽标提示，登录或退出账号时自动同步清理旧缓存。
- **播放栏音质即时切换 (SoundQualityType Menu)**：
  - 底部悬浮播放栏（PlayerBar）新增紧凑精致的 Apple Music 风格音质角标，位于「喜欢 (Like)」按钮正前方；
  - 原生下拉菜单支持一键切换 **标准 (128K)**、**极高 (320K)**、**无损 (FLAC)**、**Hi-Res**、**高清环绕声**、**沉浸环绕声**、**超清母带**；
  - 播放中支持热切换无缝重载，保持当前进度继续播放，并自动持久化记忆音质偏好。

### 2. 🪟 独立桌面悬浮歌词系统 (Desktop Lyrics Window)
- **原生独立悬浮面板 (`DesktopLyricsPanel`)**：
  - 采用系统级 `NSPanel` 创建无边框置顶悬浮窗，支持全屏游戏与多应用工作时常驻桌面；
  - **防穿透与锁定模式**：支持一键锁定歌词窗口（`⇧ + ⌘ + L`），锁定后鼠标事件完全穿透至下层桌面，右上角智能显现胶囊解锁按钮；
  - **无级尺寸拖拽与字号调节**：支持通过右下角拉手实时调整窗口尺寸，并提供 `A-` / `A+` 无级字号调节；
  - **3 套背景风格自由切换**：深黑半透毛玻璃 (Dark Glass)、浅白高透毛玻璃 (Light Glass)、完全透明 (Transparent)；
  - **智能双行排版与翻译对照**：第一行毫秒级逐字高亮，第二行自适应呈现双语翻译或下一句预告。

### 3. 🎛️ 状态栏常驻迷你控制器与真音频频谱律动动效 (MenuBar Mini Player & Audio-Reactive Rhythm)
- **原生 macOS 菜单栏常驻交互**：
  - 系统菜单栏右侧常驻经典三彩色音符图标，轻点即刻弹出轻量交互控制器；
  - 呈现高精度微缩专辑封面、曲名与歌手、播放/暂停/切歌、交互式进度滑块、喜欢、实时音量控制；
  - 提供快捷切换桌面悬浮歌词与唤醒主界面的快捷操作。
- **三音符真音频声学律动动效 (Audio-Reactive Spectrum Animation)**：
  - **真实三频声学映射**：基于 `MTAudioProcessingTap` 零延迟挂载到播放管线，利用 Apple Accelerate 框架执行毫秒级单精度 `vDSP FFT` 频域分解：
    - **音符 1（明黄 ♩ / 低音 Bass）**：隔离 20Hz ~ 250Hz 底鼓与 808 贝斯低频，重鼓点打击时向上爆发弹跳；
    - **音符 2（洋红 ♩ / 中音 Mid）**：捕捉 250Hz ~ 3500Hz 人声歌唱与钢琴吉他主旋律起伏；
    - **音符 3（靛青 ♩ / 高音 Treble）**：响应 3500Hz ~ 16000Hz 踩镲、镲片打击与空气感高频；
  - **平滑沉底与大行程弹跳动力学**：歌曲起播时音符以优雅 Ease-out 曲线温和降落至状态栏底部舞台基准面，释放出高达 **5.4pt ~ 5.8pt** 的充沛弹跳行程（占菜单栏整体高度 30% 以上），重击鼓点极具张力与打击感；
  - **优雅平滑归位与零耗管线**：暂停时音符顺滑升回居中静止基线；结合 Attack 瞬态响应与 Decay 重力阻尼模拟，硬件图层直接提交合成（经 Xcode Instruments Time Profiler 实测单帧耗时 < 0.002ms，CPU 负载 < 0.01%）；支持在菜单栏一键开启/关闭动效。

### 4. 🎵 音频无爆音微淡出与自然交叉渐变引擎 (Micro-Fade Transition & Seamless Crossfade)
- **无爆音平滑换轨引擎 (Micro-Fade Transition Engine)**：
  - 用户手动切歌或换轨时，执行 **20ms 快速微淡出 + 静音安全换轨 + 35ms 优雅微淡入**，彻底消灭 PCM 波形截断产生的硬电爆音与收音机杂音；
  - 接入快速连点切歌防抖缓冲机制与会话令牌 (`UUID SessionId`)，高频切歌不串音。
- **音频平滑交叉渐变 (Natural Crossfade)**：
  - 歌曲末尾自动启用双 AVPlayer 实例进行自然淡出与淡入交叠过渡（时长可在菜单栏自定义）；
  - 结合播放结束通知拦截机制，在两曲交界处平滑无缝升格为主播放器，彻底解决曲末切歌时下一曲开头跳闪与重播问题。
- **智能夜间睡眠定时器 (Night Sleep Timer & Smooth Fade-Out)**：
  - 支持快捷设定 15 / 30 / 45 / 60 分钟及「播完当前歌曲后停止」；
  - 倒计时最后 10 秒自动开启柔和声学微淡出，逐步递减至静音后安全暂停播放，防止突兀截断惊醒用户；
  - 播放条、菜单栏与系统菜单一键直达，支持实时倒计时徽标展示，极简调度 0 闲置 CPU 损耗。

### 5. 🎤 逐字卡拉OK动效与极致渲染管线 (Karaoke & High-Performance Rendering)
- **官方毫秒级 YRC 逐字时间轴引擎**：
  - 自动对接网易云官方高级歌词接口，提取毫秒级 `yrc` 逐字时间轴数据；
  - 遇到长音拖拽时流光精准对齐，间奏停顿流光自动暂停，发音秒级同步点亮；
  - 针对无逐字轴的行级歌词，直接整行高亮，不按行时长模拟逐字扫光（估算进度与实际演唱对不上）。
- **GPU 几何 Alpha 遮罩宽度裁剪（0 CoreText 排版重构）**：
  - 告别高频重构 `LinearGradient` 造成的着色器与文本反复排版开销；
  - 底层常驻静态暗色文本，顶层常驻静态主题色文本，仅由 CoreAnimation 改变顶层图层 Mask 几何宽度（附带 8pt 边缘平滑羽化），大幅消减 CPU 开销。
- **SwiftUI 视图树 Equatable 隔离**：
  - 歌词行全面接入 `Equatable` 协议，行切换时仅重新求值 2 行（上一行与当前行），**跳过其余 98% 的非活动行计算**；
  - 仅活跃行私有子视图挂载时间监听，非活跃行 0 重绘。
- **歌词样式全功能自定义面板 (`LyricsStyleSettingsPopover`)**：
  - **排版对齐**：经典居左对齐 / 沉浸大幕居中对齐；
  - **字号规格**：标准 (24pt) / 放大 (30pt) / 巨幕 (36pt)；
  - **逐字动效**：有逐字时间轴的歌实时卡拉OK扫光，行级歌词整行高亮；
  - **景深虚焦效果 (Depth Blur)**：采用原生对比度与透明度衰减，0 GPU 卷积滤镜损耗；
  - **双语翻译对照**：外语歌词中文对照自由开关；
  - **上下边缘渐隐**：顶部与底部 48~64pt 柔和羽化遮罩；
  - **Apple Music 风格动态流光背景 (Ambient Fluid MeshGradient)**：基于封面自适应调色板生成 3x3 Metal GPU 着色器网格，以 15 FPS 极低负载驱动柔和流体漫游，仅在全屏歌词且播放时运算，暂停/最小化 0 额外开销，CPU 增幅 < 0.1%。

### 6. ⚡️ 能耗与架构级性能极致优化 (Energy Efficiency & Extreme Performance Architecture)
- **⚡️ P0 级核心热点链路与并发治理**：
  - **流媒体后台缓存生命周期与切歌协作式取消 (`StreamingCacheManager`)**：彻底消灭无序并发与游离 `Task.detached`，引入结构化 `activeCachingTasks` 任务字典；用户快速切歌或跳过时，即刻协作式取消作废音频的下载任务，杜绝无效网络带宽消耗与磁盘 I/O 争抢；建立 1 秒防抖（Debounce）合并持久化机制，消除频繁写盘。
  - **下载模块数据包节流与 SwiftUI 离散状态解耦 (`DownloadManager`)**：重构 `URLSession` 下载数据委托，增加最小 2% 增量与 200ms 时间窗口双重节流，将高频下载进度广播频率降低 95% 以上；歌曲列表单曲行视图由全局高频进度字典解耦为 `isDownloading(song.id)` 离散状态查询，彻底消灭并发下载期间 60Hz 级联界面重绘与掉帧卡顿。
  - **KVO 异步挂起彻底消除 20ms 主线程轮询盲等 (`PlayerManager`)**：将切歌换轨与交叉渐变中的 `while true { Task.sleep(20ms) }` 盲等轮询，彻底重构为基于 AVPlayerItem KVO 状态通知的单次异步挂起等待（`waitUntilReadyToPlay`），结合 `os_unfair_lock` 线程安全锁，消灭主线程 CPU 盲跑。
- **⚡️ P1 级内存开销消减与渲染管线轻量化**：
  - **零堆分配虚拟索引集合 (`IndexedCollection`)**：实现遵循 `RandomAccessCollection` 与 `Identifiable` 的虚拟索引序列，全面替换全应用 8 大列表（歌单、专辑、电台、排行榜、每日推荐、本地下载、搜索、历史）中的 `Array(collection.enumerated())`，彻底消灭百万级堆内存临时分配与列表滑动微卡。
  - **DateFormatter 静态单例缓存 (`HistoryManager`)**：将播放历史记录的高频日期格式化工具收归为静态单例缓存，列表快速滚动时 0 格式化器堆开销。
  - **锁屏与系统媒体控制封面 `CGImage` 零开销直读 (`NowPlayingService`)**：废弃 CPU 密集型 `image.tiffRepresentation` TIFF 编解码，纳秒级直读硬件 `CGImage`，提升锁屏响应度并减少瞬时内存毛刺。
- **⚡️ P2 级状态栏硬件律动与编译器全链路优化**：
  - **状态栏三频真实声学律动动效 (`MenuBarIconManager` & `AudioSpectrumManager`)**：MTAudioProcessingTap 零开销单精度 vDSP FFT 实时频域分解，30 FPS 定时器直接驱动状态栏音符 CALayer GPU 硬件图层平移（`CATransaction.setDisableActions(true)`），CPU 占用率低于 0.2%。
  - **编译管线性能与体积强化**：Xcode Release 配置全面开启 `LLVM_LTO = YES` (全程序链接时优化) 与 `DEAD_CODE_STRIPPING = YES` (无用符号裁剪)，大幅缩减二进制产物体积并提升指令内联与执行效率。
- **智能静默预加载 (Smart Audio & Lyrics Prefetching)**：
  - 歌曲播放至剩余 15 秒（或进度超过 80%）时，后台隐蔽预取下一首音频直链及毫秒级逐字歌词，换轨实现真正的 **0ms 瞬间秒开**，彻底告别缓冲等待。
- **真实仪器采样能耗基准 (Time Profiler Verified)**：
  > *注：以下性能基准数据基于 Apple Silicon (M 系列芯片) 环境下，使用 Xcode Instruments (Time Profiler) 进行真实场景采样测得。*
  - **主界面静置播放**：平均 CPU 占用率稳定在约 **6.2%**（主要为 CoreAudio 原生硬件解码开销）；
  - **全屏动态逐字歌词展开**：平均 CPU 占用率稳定在约 **12% ~ 14%**（与 Apple Music 原生全屏歌词处于同一水准）。
- **自适应时间观察器分频 (Adaptive Tick Throttling)**：
  - 在未打开歌词页面时，AVPlayer 时间广播自动降频至 **~3.3Hz（每 300ms 一次）**，消减 66% 主线程无意义唤醒；
  - 仅在逐字歌词扫光时以 10Hz 全频响应保障丝滑。
- **1Hz 秒级时钟解耦**：
  - 播放时间文本解耦为独立的 `currentSecond: Int`，每秒仅排版计算 1 次，消减 90% 的字符串拼接。
- **内存热缓存机制 (Hot Data Cache)**：
  - 首页横幅、推荐歌单与榜单接入 `HomeDataCache` 与 `BrowseDataCache`，二次浏览毫秒级秒开。

### 7. 🔐 系统级安全与数据持久化强化 (Security & Data Integrity)
- **macOS Keychain 钥匙串集成 (`KeychainHelper`)**：
  - 用户登录凭据与敏感 Cookie 统一通过系统安全钥匙串（`kSecClassGenericPassword`）加密存储，彻底告别明文 UserDefaults 存储；
  - 启动时自动无缝从旧版配置迁移至 Keychain。
- **APICache 安全哈希、NSCache 内存防爆与 150MB LRU 磁盘配额**：
  - L1 内存缓存接入 `NSCache` 并设定 500 条容量上限，同时响应系统内存警戒自动释放，杜绝长期运行内存无界增长；
  - 采用 CryptoKit SHA-256 哈希命名磁盘缓存，命中读取时自动刷新文件修改时间戳，实现真正按访问时间排序的 LRU（最近最少使用）自动淘汰机制；
  - 引入 150MB 磁盘缓存预算，防止磁盘空间无限膨胀。
- **严格单所有权下载管理器 (`@MainActor DownloadManager`)**：
  - 集中并发状态至主线程调度器，彻底废弃 `@unchecked Sendable`；
  - 采用清晰的任务生命周期状态机，杜绝并发下载与失败重试时的计数不平衡与数据竞争。

### 8. 🔄 可信安装链与原子自动更新 (Atomic Auto-Updater with Rollback)
- **包完整性与 Codesign 代码签名校验**：
  - 安装更新前自动通过系统 `codesign --verify --deep --strict` 验证二进制与 Bundle 完整性；
  - 全流程检查 `Process.terminationStatus` 退出码，解压、挂载与复制任何一步失败立即终止。
- **原子备份与失败自动秒级回滚 (`.orcamusic_backup`)**：
  - 替换旧 App 前先重命名为备份副本，ditto 写入失败时自动原子级原地恢复旧版本，坚决避免更新失败导致应用损毁无法启动。

### 9. 📁 自建歌单与资料库系统 (Custom Playlists & Library)
- **自建本地歌单管理 (`CustomPlaylistManager`)**：
  - 支持创建任意多个个性化歌单、编辑歌单名称与封面；
  - 任意歌曲右键即可一键「添加到歌单」；
  - 详情页采用与官方歌单一致的吸顶常驻头部与返回按钮联动布局。
- **全功能「本地音乐导入」**：
  - 支持从访达（Finder）直接拖拽单曲、多曲或文件夹导入；
  - 全面支持 `MP3`、`FLAC`、`M4A`、`WAV`、`AAC`、`AIFF`、`ALAC`、`OGG`；
  - 自动提取音频内嵌高清封面与 ID3 元数据，优先匹配同目录同名伴生 `.lrc` 文件。

### 10. 🔊 原生音频输出设备切换与流体音量交互 (Audio Device & Fluid Volume System)
- **CoreAudio 系统级音频输出即时切换**：
  - 随时在内置扬声器、AirPods、蓝牙耳机、HDMI 外接显示器、USB 专业声卡之间热切换，并自动标注 AirPods 专属标识。
- **SF Symbols 5 原生分层逐级动效**：
  - 调节音量时喇叭锥体定点居左锚定，弧线逐层生长或褪去，彻底消除生硬硬切与滑块水平震颤。
- **全局一键快速静音与恢复**：点击喇叭图标一键静音，再次点击平滑恢复此前音量。

### 11. 🎨 6 套清新自然主题配色系统 (Adaptive Color Themes)
- 🌿 **薄荷清风 (Mint Breeze)**：灵动清凉，初春微风般听觉呼吸感；
- 🌊 **海风清蓝 (Sea Breeze)**：澄澈蔚蓝，视野辽阔宁静，还原 Apple 经典水蓝意境；
- 🌸 **樱花柔粉 (Sakura Pink)**：温润轻盈，升华原生 Apple Music 经典粉质感；
- 🍵 **抹茶初夏 (Matcha Green)**：自然素雅，森林系治愈色调，柔和护眼；
- 🍑 **蜜桃日落 (Peach Sunset)**：元气甜橙，落日余晖洒在唱片机上；
- 🪻 **薰衣草紫 (Lavender Mist)**：梦幻罗兰，雅致轻奢，夜间聆听绝佳。

### 12. 🌐 国际化多语言支持 (Multi-Language Localization)
- 全面支持 **简体中文 (zh-Hans)**、**English**、**繁體中文 (zh-Hant)** 三种语言环境；
- 支持在应用内即时热切换语言，全局秒级更新，无需重启应用。

---

## ⌨️ 全局键盘快捷键

| 快捷键 | 功能描述 |
| :--- | :--- |
| `Space` (空格键) | 播放 / 暂停当前歌曲 |
| `⌘ + →` | 下一首 |
| `⌘ + ←` | 上一首 |
| `⌘ + ↑` | 增加音量 (+5%) |
| `⌘ + ↓` | 降低音量 (-5%) |
| `⌘ + L` | 打开 / 关闭全屏动态歌词页面 |
| `⇧ + ⌘ + D` | 打开 / 隐藏**桌面悬浮歌词** |
| `⇧ + ⌘ + L` | **锁定 / 解锁**桌面歌词窗口 |
| `⌘ + O` | **导入本地音频文件或文件夹** |
| `⌘ + ,` | 打开**音源与试听设置**（导入 JS 脚本 / 自定义服务 / 清空音频缓存） |
| `⌘ + [` | 返回上一级页面 |
| `ESC` | 退出全屏动态歌词视图 |
| `Tab` | 切换界面焦点元素进行键盘导航 |

---

## 🛠️ 项目架构

```
OrcaMusic/
├── OrcaMusicApp.swift                  # 应用程序入口：全局环境注入、顶部原生菜单栏、快捷指令
├── ContentView.swift                # 主框架总控：SplitView、深层导航栈、全局快捷键、窗口材质
├── ThemeManager.swift               # 主题管理器：6套清新配色、歌词柔和渐变、持久化与色温状态
├── PlayerManager.swift (+Playback/SongLoading/Observers/Crossfade/Preload/Queue) # 播放核心引擎：AVPlayer、音质切换、交叉渐变、预加载与队列
├── StreamingCacheManager.swift       # 边播边存流式缓存管理器：结构化并发、智能分片缓存与去抖持久化
├── LyricsService.swift               # 歌词领域服务：YRC 逐字解析、LRC 对齐、翻译匹配、O(1) 索引搜索
├── NowPlayingService.swift           # 系统级媒体集成：MPNowPlayingInfoCenter、MPRemoteCommandCenter、锁屏控制
├── DesktopLyricsManager.swift (+Settings) # 桌面歌词管理器：独立 NSPanel 置顶窗口控制、尺寸调节、锁定穿透
├── CustomPlaylistManager.swift       # 自建本地歌单持久化管理器：歌单创建、增删改查
├── DownloadManager.swift (+Import/Metadata/Operations/URLSession) # 离线下载与本地导入引擎：@MainActor 并发调度、ID3提取、LRC关联
├── HistoryManager.swift              # 本地播放历史记录管理器：播放足迹持久化与增删改查
├── UpdateManager.swift (+Installer)  # 可信自动更新管理器：Codesign 校验、原子备份回滚、下载替换
├── LanguageManager.swift             # 国际化语言管理器：简体/英文/繁体实时免重启无缝切换
├── AudioSourceManager.swift          # 可配置音源管理器：JS 脚本导入、自定义 HTTP/后端服务、优先级排序与线程安全同步
├── AudioDeviceManager.swift          # CoreAudio 音频设备管理器：输出设备枚举与热切换
├── AudioSpectrumManager.swift (+Analysis) # 实时音频频谱引擎：MTAudioProcessingTap + vDSP FFT 三频段 (Bass/Mid/Treble) 声学律动
├── MenuBarIconManager.swift (+Popover) # 状态栏动效管理器：音符独立切片渲染、沉底大行程律动、全屏弹出层与平滑归位
├── PerformanceMetricsManager.swift   # MetricKit 系统级度量管理器：启动首帧耗时、主线程 Hangs 与滚动 Hitch 监控
├── StructModel.swift                 # 侧边栏导航定义与通用数据模型
│
├── Network/
│   ├── NetworkManager.swift (+API/Auth/Cache/Discovery) # 原生直连网络层：基于 NCMClient 的 EAPI/WeAPI 官方直连、智能换源解灰
│   ├── KeychainHelper.swift          # 系统钥匙串辅助类：安全保存敏感用户 Cookie 与 Token
│   └── APIModels.swift (+Music/Radio/User) # 数据模型映射：LyricLine、LyricWord、APISong 等 (Sendable / Codable)
│
└── Views/
    ├── Sidebar.swift                 # 原生侧边栏 (发现 + 资料库 + 自建歌单列表 + 主题/语言入口)
    ├── PlayerBar.swift               # 底部悬浮胶囊播放栏 (进度条/音质即时切换/平滑动效音量/设备切换/待播清单/红心)
    ├── MenuBarView.swift             # 系统状态栏常驻下拉迷你播放器组件
    ├── LyricsView.swift (+LeftArtSection/ScrollArea) # 全屏动态歌词视图 (悬停唤醒顶栏/双语对照/流光背景/Equatable隔离)
    ├── LyricsStyleSettingsView.swift (+Popover) # 歌词显示样式弹窗 (对齐/字号/景深虚焦/边缘渐隐) & GPU 遮罩卡拉OK组件
    ├── DesktopLyricsView.swift (+DisplayArea/SettingsWindowView) # 桌面悬浮歌词窗口视图 (深黑/浅白/透明样式、A-/A+字号调节、锁定解锁)
    ├── CustomPlaylistDetailView.swift# 自建歌单详情页 (吸顶常驻头部联动、歌曲管理)
    ├── ImagePipelineManager.swift & SongCoverThumbnailView.swift # 端云协同缩略图降采样与二级缓存图片管线
    ├── PlaylistSquareView.swift      # 「歌单广场」视图 (全部分类标签筛选、高品质歌单瀑布流)
    ├── HistoryView.swift             # 「播放历史」专属视图 (足迹列表、一键播放、记录清理)
    ├── DownloadedSongsView.swift     # 「本地与下载」专属资料库页面 (拖拽接收/胶囊筛选/访达定位)
    ├── AudioDevicePickerView.swift   # 音频输出设备切换弹出组件
    ├── AudioQualityBadgeView.swift   # 音质规格徽标与试听 30s 状态弹窗组件
    ├── AudioSourceSettingsView.swift # 音源优先级配置、JS 脚本导入与流媒体缓存管理面板
    ├── SharedUIComponents.swift      # 全局可复用 SwiftUI 高性能视图组件与格式化器集合
    ├── LanguagePickerView.swift      # 多语言切换弹窗
    ├── UpdateModalView.swift         # 新版本检测与升级提示弹窗
    ├── ThemePickerView.swift         # 主题选择弹出面板与网格卡片
    ├── NightBokehBackground.swift    # 城市夜景多层散景流光背景 (19个虚实景深光斑)
    ├── FluidAuraNSView.swift & AmbientMeshGradientView.swift # CoreAnimation 硬件加速流光画布与自适应调色板提取
    ├── UnifiedSongRow.swift          # 全局通用单曲行组件 (序号/波形/封面/标题/喜欢/下载/右键菜单)
    ├── PlaybackActionBar.swift       # 全局播放操作栏 (播放全部/随机播放/下载全部)
    ├── DownloadButton.swift          # 全局三态动态下载按钮 (未下载/进度环/已下载)
    ├── HomeView.swift                # 「现在就听」主页：聚焦横幅、推荐歌单、新歌网格
    ├── BrowseView.swift              # 「浏览」页面
    ├── RadioView.swift               # 「广播」主页：电台横幅、热门推荐、节目榜单、分类探索
    ├── RadioDetailView.swift         # 电台与播客详情页 (常驻吸顶导航与节目单)
    ├── DailyRecommendView.swift      # 「每日推荐」动态日历卡片页
    ├── PlaylistDetailView.swift      # 歌单详情页
    ├── AlbumDetailView.swift         # 专辑详情页
    ├── ArtistDetailView.swift        # 歌手详情页 (热门歌曲 Top 50 + 专辑网格)
    ├── QueueView.swift               # 待播清单弹出面板
    ├── SearchView.swift              # 音乐搜索与热搜榜
    ├── SongsView.swift               # 歌曲排行榜列表
    ├── AlbumsView.swift              # 新碟上架网格
    ├── ArtistsView.swift             # 热门歌手网格
    ├── LoginView.swift               # 二维码 / 验证码 双模式登录页面
    └── WindowToolbarAccessor.swift   # 原生窗口工具栏透明度与标题栏微调辅助器 (单次配置防循环)
```

---

## 🚀 快速上手与本地运行

### 环境要求
- **macOS**：最低支持 **macOS 14.0 (Sonoma)** 及以上版本 (全面支持 Apple Silicon 与 Intel 架构)。
  > **ℹ️ 系统兼容性说明**：`@Observable` / `@Bindable`、`.symbolEffect`、`.scrollTargetLayout`、`.onKeyPress`、`.toolbarBackground(.hidden, for: .windowToolbar)` 等特性均自 macOS 14 起可用。唯一需要降级的 macOS 15 特性是 `.containerBackground(.thinMaterial, for: .window)`：在 macOS 14 上会自动回退为 `.background(.thinMaterial)`，窗口材质观感保持一致；macOS 15+ 继续使用原生窗口背景。Xcode 26+ 构建时会启用系统支持的 MetricKit 监控；Xcode 16.2 因当前 macOS SDK 未暴露相应指标接口会自动跳过该可选监控，不影响播放、歌词与界面功能。
- **Xcode**：Xcode 16.2 或更高版本（项目文件格式与 Swift 语法已兼容 Xcode 16.2；Xcode 26+ 会使用更完整的系统 API 分支；CI 使用 macOS 15 + Xcode 16.2）
- **后端服务**：**无需配置任何外部服务**（内置 Swift 原生 SDK 直连网易云，彻底脱离 Node.js / Docker）

### 1. 克隆与打开项目
```bash
git clone https://github.com/fireinrain/OrcaMusic.git
cd OrcaMusic
open OrcaMusic.xcodeproj
```

### 2. 编译与运行
- 在 Xcode 顶部选择目标设备为 **My Mac**；
- Xcode 会通过 Swift Package Manager 自动解析并下载 `NeteaseCloudMusicAPI-Swift` 原生依赖包；
- 按下快捷键 `⌘ + R` 即可直接编译并启动应用；
- 或者在终端使用命令行构建 Release 包：
```bash
xcodebuild -project OrcaMusic.xcodeproj -scheme OrcaMusic -destination 'platform=macOS' -configuration Release build
```

---

## 🛡️ 沙盒与存储机制说明

- **离线音乐与歌词存储**：  
  所有下载与导入的离线音乐、歌词与封面安全保存在专属存储沙盒目录中：  
  `~/Library/Containers/com.golove.OrcaMusic/Data/Documents/Downloads/`
- **安全凭证存储**：  
  网易云账号 Cookie 与认证凭据安全存放在 macOS 系统的加密 Keychain 钥匙串中。
- 支持通过 `NSWorkspace` 原生唤醒访达直接高亮定位目标音频文件，无需额外的外部文件读写授权弹窗。

---

## ⚠️ 常见问题排查 (FAQ)

### 是否支持 macOS 14 (Sonoma) 或更早系统？
**支持 macOS 14.0 (Sonoma)**，构建目标与最低部署版本已统一为 **macOS 14.0**。
macOS 14 上仅窗口背景采用兼容回退（`.background(.thinMaterial)` 替代 macOS 15 的 `.containerBackground(.thinMaterial, for: .window)`），其余核心界面、播放、歌词、菜单栏与下载功能均保持原生支持。macOS 13 及更早版本不在支持范围内。

### 安装后 macOS 提示「文件已损坏，无法打开」？
由于 macOS Gatekeeper 安全机制，从第三方渠道下载未经过 Apple 公证签名的发布包可能被系统隔离。请在终端执行以下命令解除安全隔离限制：
```bash
sudo xattr -dr com.apple.quarantine /Applications/OrcaMusic.app
```

---

## 📝 更新日志 (Release Notes)

### [v0.4.8] - 2026-12-28
- **⚡️ 滚动性能优化**：重写 macOS 14 横向轮播布局测量，移除滚动过程中的 SwiftUI Preference / GeometryReader 高频刷新，改由 `NSScrollView` 直接观察尺寸与位置变化。
- **🖼️ 图片与列表性能**：本地封面纳入统一并发限流与缓存管线；侧边栏、首页、广播、搜索历史与歌曲行改为懒加载或缩小观察范围，减少滚动时整行重算。
- **🎨 背景与材质优化**：夜景散景背景改为离屏渲染缓存，歌词封面模糊改为异步 LRU 缓存，吸顶标题栏使用轻量背景替代实时毛玻璃，并支持系统「减弱动态效果」。
- **🔍 搜索分页**：搜索结果恢复滚动瀑布式加载，支持 `limit + offset` 分页、自动去重、底部加载指示、搜索切换取消与过期响应隔离。
- **🔊 播放稳定性**：修复换曲、取消淡入淡出、音质切换等场景下音量可能停留为 0 导致「进度在走但没声音」的问题，并增加播放失败与卡顿通知处理及静音自动恢复。
- **🌐 网络稳定性**：统一 API、图片与媒体下载超时配置，为瞬时网络错误、限流及服务端异常增加指数退避重试，并支持任务取消。
- **⬆️ 上游功能合并**：合并上游 `v0.4.7` 更新，引入桌面歌词、热门歌手、我喜欢的音乐、表格列与多语言等改进；继续支持 macOS 14.0+ 与 Xcode 16.2 / Xcode 27 双工具链。

### [v0.4.6] - 2026-12-24
- **🎤 歌词**：仅真实 YRC 逐字时间轴才逐字扫光，行级歌词整行高亮不假扫；逐字换行按词流式排版；高光纯白、底色灰；歌词页背景改为封面预模糊静态背景，切歌平滑交叉淡入，CPU 从约 35% 降到约 10%。
- **🖥️ 桌面歌词**：背景只保留磨砂与全透，磨砂圆角无尖角；宽度滑块改原生控件可正常拖动；未锁定时控件常显，锁定后全隐藏并鼠标穿透（⇧⌘L 解锁）。
- **🔥 发现**：现在就听新增热门歌手与新碟上架区块及「查看更多」；排行榜页新增排行榜 / 新碟上架 / 热门歌手三选项；热门歌手支持全部 / 华语 / 欧美 / 日韩筛选与前三名大图卡；歌手页热门歌曲双列排版。
- **❤️ 资料库**：侧边栏新增「我喜欢的音乐」（未登录点红心先存本地，登录后同步网易云），播放历史 / 我喜欢的音乐 / 本地与下载显示歌曲数；选中行跟随个性化主题色；窗口缩放时侧边栏不再被挤压。
- **📋 表格**：所有歌曲列表列宽合理分配，新增「喜欢」列与音质标签（Hi-Res / 无损 / 320K），艺人与专辑均可点击跳转，本地与下载同样支持。
- **🌐 本地化**：全面排查补齐英文 / 繁中翻译约 195 条，音源设置、睡眠定时等弹窗不再漏中文；音源设置弹窗改为毛玻璃材质。
- **⚡️ 性能**：普通播放 CPU 从约 8% 降到约 5%（菜单栏频谱动画降至 15fps）；歌词页背景预模糊缓存，不再每帧重模糊全屏。
- **🔌 音源**：新增内置「七零喵」解灰源并置于队列首位；换源结果校验完整时长，拒绝 30s 试听片段冒充完整歌曲；试听时自动重试官方标准音质；启动即初始化音源配置，修复未打开音源设置时换源不生效的问题。
- **📁 下载目录**：下载与本地导入迁移到应用支持目录，启动不再反复弹文件夹权限，已有下载自动迁移。
- **🧪 测试**：64 项单元测试全部通过；睡眠定时断言跟随当前语言，英文 CI 环境同样通过。

#### 🐋 OrcaMusic 更名、macOS 14 最低支持与双工具链兼容
- **🖥️ macOS 14.0 最低支持**：
  - 全部构建配置部署目标统一为 `MACOSX_DEPLOYMENT_TARGET = 14.0`；
  - macOS 14 上窗口背景回退为 `.background(.thinMaterial)`（macOS 15+ 继续使用 `.containerBackground(..., for: .window)`）；
  - MetricKit、`.glassEffect` 等较新 SDK API 按编译期能力检测启用或跳过。
- **🧰 Xcode 16.2 与 Xcode 27 双工具链兼容**：
  - 工程 `objectVersion` 调整为 77，补齐 Xcode 16.2 / Swift 5 无法自动合成的 SwiftUI 初始化器；
  - 修复 Swift 6.2 下 MetricKit 协议遵循与默认 MainActor 隔离导致的 `Codable` conformance 隔离错误。
- **🪟 弹层边界修复**：语言与主题选择框改用 `NSPopover` 并夹紧到主窗口内，不再越过应用左边界；独立 HostingController 显式注入 `ThemeManager` / `LanguageManager` 环境，修复点击语言时闪退。
- **🖼️ Dock 图标**：AppIcon 全部尺寸应用 macOS 风格圆角遮罩。
- **🔄 发布流程**：Release 工作流支持手动输入版本号，并在打包前强制校验 `Info.plist` 与 `x86_64`/`arm64` 两个 slice 的 `minos 14.0`。


### [v0.4.5] - 2026-12-14
#### 🎛️ 可配置音源管理、30s 试听缓存隔离与 UI 架构精简
- **🔌 可配置音源优先级框架 (`AudioSourceManager` & `AudioSourceSettingsView`)**：
  - 接入 SDK `JSScriptSource`、`CustomURLSource` 与 `ServerUnblockSource` 完整能力，新增「音源与试听设置」面板（支持菜单栏 `⌘,`、侧边栏底部入口与播放条音质弹窗直达）；
  - 支持用户导入本地 `.js` 音源脚本（兼容洛雪插件 `globalThis.lx` 与通用 `getUrl` 格式）以及添加自定义 HTTP API / 自建后端服务（`/song/url/match`、`/song/url/ncmget`），支持开关、上下调整优先级、恢复默认与 URL/脚本边界校验；
  - `NetworkAPI.songURLWithSpec` 自动补全歌曲 **歌名与歌手** 参数匹配音源（调用方直传或自动回查 `songDetail`），高音质未命中时自动降级 `320` 重试，并根据实际返回扩展名校准 `AudioQualitySpec` 规格展示。
- **🛡️ 30s 试听片段识别与磁盘缓存隔离**：
  - 修复仅获取到 30s 试听链接时仍被 `StreamingCacheManager` 落盘缓存的问题（`isTrial == true` 时禁止写入缓存，读取旧记录若标记为试听会自动清理）；
  - `NetworkAuth` 在登录或退出账号导致 `cookie` 变更时同步清空 `APICache` 与 `StreamingCacheManager`，彻底消除游客期 30s 试听缓存污染 VIP 登录后播放的隐患；
  - 下载任务若最终仅返回试听片段将拒绝落盘并明确报错提示；播放条 `AudioQualityBadgeView` 新增橙色 `试听 30s` 徽标与音频来源展示。
- **✨ 视图组件整合、窗口工具栏重构与测试基准完善**：
  - 抽取统一复用组件库 `SharedUIComponents`，统一多处列表、卡片、弹窗头部与侧边栏胶囊按钮实现；优化 `WindowToolbarAccessor` 标题栏/侧边栏折叠对齐与 `README.md` 程序截图；
  - 新增 `AudioSourceManagerTests`、`SidebarToggleTests` 与 `PerformanceBenchmarkTests`，补充试听缓存隔离测试，全工程保持 Swift 6 严格并发 **0 编译警告** 与 **63 项单元测试全部通过**。

### [v0.4.4] - 2026-12-13
#### 🛡️ 全链路安全加固、严格并发零警告闭环与性能深度治理
- **🔐 自动更新与账号会话安全加固**：
  - `UpdateManager` 强制执行 GitHub 可信域名白名单、严格 `com.golove.OrcaMusic` Bundle ID 全等校验、`SHA256SUMS.txt` 摘要核验、Team ID 校验与进程异常防护；Release CI 补充 `--options runtime --entitlements` 签名参数并输出 SHA-256 校验清单。
  - 修复退出登录无法清理 `NCMClient` 内存 Cookie 的残留漏洞，优化 `KeychainHelper` 原子更新策略。
- **🎧 播放状态机、流缓存与实时音频并发安全**：
  - `StreamingCacheManager` 按音质分键隔离缓存并修复任务取消竞态；`PlayerManager` 修复随机切歌预加载一致性、`preloadedLyrics` 时序、交叉渐变状态切换与 `NotificationCenter` 观察者生命周期。
  - 抽离 `nonisolated` + `OSAllocatedUnfairLock` 保护的 `AudioTapBuffer` 与硬件监听锁箱，全面消除 CoreAudio 实时线程与 `@MainActor` 隔离冲突；全工程开启 **`SWIFT_STRICT_CONCURRENCY = complete`** 保持 **0 编译警告**。
- **⚡️ 渲染零无效重排、缓存闭环与节能优化**：
  - 修复 SwiftUI 列表下载状态离散订阅、`LyricLineRowView` 按值 `Equatable` 隔离、`IndexedCollection` 零堆替换与行内独立悬停状态；移除私有 `NSScrollerImp` runtime swizzling，改用公开 AppKit Overlay API。
  - 打通 `APICache`（编译期 `Sendable + Codable` 修复 L2 磁盘恢复、串行写盘、单飞去重与错误码过滤）、`ThumbnailDiskCache`（200 MB LRU 上限）与后台 `CGImage` 硬解；补充 30Hz 定时器按窗口可见性自动降频（4Hz）与熄屏休眠停表；持久化队列引入 500ms 防抖与损坏备份。
- **🧪 工程化与 CI 门禁体系**：
  - 统一接入隐私脱敏 `AppLogger`（`os.Logger`），固定 `NeteaseCloudMusicAPI-Swift` 依赖版本，新增 GitHub Actions PR/发布测试门禁 `.github/workflows/ci.yml`，隔离单元测试沙盒并扩充至 **50 项全绿单元测试**；规范化应用图标与菜单栏图标资源命名。

### [v0.4.3] - 2026-12-02
#### 🎧 状态栏真实声学三频律动修复与全链路稳定性治理
- **🔊 修复 `AudioSpectrumManager` 声学频谱采集失效问题**：
  - 修复 `MTAudioProcessingTap` 实时音频回调中按值拷贝 `AudioBufferList` 导致非交错双声道（`mNumberBuffers == 2`）右声道指针越界、引发 `avgBass` / `peakBass` 被污染为 `inf` 并使状态栏音符无法跳动的致命 Bug；
  - 改用 `UnsafeMutableAudioBufferListPointer` 直接访问各声道缓冲区，补充 `mDataByteSize` 边界保护、`Float32` / `Int16` / `Int32` PCM 归一化、多声道交错 stride 兼容、小帧回调 `memmove` 连续滑窗及非有限值防护；
  - 为 `attachTap` / `activateTap` 补齐 `@MainActor` 隔离并以弱键映射跟踪每个 `AVPlayerItem` 探针，解决交叉渐变取消时活跃探针丢失问题；`reset()` 同步重置峰值追踪器与采样缓存；
  - `MenuBarIconManager.setup` 末尾同步初始播放状态。
- **⚠️ 全工程 Xcode 编译警告清零 & 单元测试修复**：
  - 修复 `AudioQualitySpec`（`@retroactive Identifiable`）、`DownloadManager`（`@unchecked Sendable`）、`StreamingCacheManager`（`nonisolated static loadIndex`）、`LyricsService`（移除冗余 `await`）、`DesktopLyricsManager` 与 `SleepTimerManager`（`MainActor.assumeIsolated`）全部编译与 Swift 6 并发隔离警告，Debug 与 Release 均实现 **0 警告** 通过；
  - 修复 `APICacheTests` 与 `SleepTimerTests` 测试编译错误，清理无效测试草稿并新增 `AudioSpectrumManagerTests`，23 项单元测试全部通过。
- **🧱 代码模块化拆分与渲染性能持续优化**：
  - 将 `PlayerManager`、`DownloadManager`、`NetworkManager`、`APIModels`、`AudioSpectrumManager`、`MenuBarIconManager`、`DesktopLyricsManager`、`UpdateManager` 及首页/歌词/电台/队列/登录视图拆分为职责清晰的独立子模块；
  - 引入 CoreAnimation 硬件加速流光画布 `FluidAuraNSView`、端云协同缩略图降采样二级缓存管线 `ImagePipelineManager` 及 `IndexedCollection` 列表优化。

### [v0.4.2] - 2026-11-16
#### ⚡️ 核心架构与极致性能重构 (P0 / P1 / P2)
- **⚡️ P0 级流媒体与并发生命周期治理**：
  - **流媒体边播边存生命周期治理**：重构 `StreamingCacheManager`，彻底消除游离 `Task.detached`，引入结构化并发任务字典 `activeCachingTasks`；切歌或跳过时秒级协作式取消作废音频下载，停止无意义网络带宽消耗；
  - **流式索引写入去抖**：为 `saveIndex()` 增加 1 秒防抖（Debounce）合并持久化机制，消除频繁高频写盘与 I/O 争抢；
  - **下载模块数据包节流**：重构 `DownloadManager` 下载数据委托，增加 200ms 时间窗口与 2% 最小增量双重节流，广播频率削减 95% 以上；
  - **SwiftUI 离散状态解耦**：歌曲列表单曲行视图由全局高频进度字典解耦为 `isDownloading(song.id)` 离散状态查询，消灭下载期间 60Hz 级联全列表无效重绘；
  - **消除主线程轮询盲等**：重构 `PlayerManager` 中的 `waitUntilReadyToPlay`，基于 KVO 状态通知与 `os_unfair_lock` 一次性异步挂起等待，彻底消灭换轨与交叉渐变时的 `while true { Task.sleep(20ms) }` 盲等循环。
- **⚡️ P1 级内存开销消减与渲染管线轻量化**：
  - **零堆分配虚拟索引集合**：新增 `IndexedCollection`，全面替换 8 大列表（歌单/专辑/电台/排行榜/每日推荐/本地下载/搜索/历史）中的 `Array(collection.enumerated())`，彻底消除百万级堆内存临时分配与列表滑动微卡；
  - **日期格式化器静态单例缓存**：`HistoryManager` 静态单例缓存 `DateFormatter`，消除播放历史列表滑动时的格式化器堆开销；
  - **锁屏封面直读硬件图层**：`NowPlayingService` 废弃 CPU 密集型 `image.tiffRepresentation` TIFF 编解码，纳秒级直读硬件 `CGImage`，提升锁屏响应度并消除内存毛刺。
- **⚡️ P2 级状态栏硬件律动与编译器全链路优化**：
  - **状态栏三频真实声学律动动效**：系统状态栏音符图标全面接入 `AudioSpectrumManager` 真实三频（低音/中音/高音）声学律动，基于 Apple Accelerate vDSP 单精度 FFT 实时分析，30 FPS 定时器直接驱动 GPU `CALayer` 硬件位移（`CATransaction.setDisableActions(true)`），CPU 占用率低于 0.2%；
  - **编译器全链路优化**：Xcode Release 配置开启 `LLVM_LTO = YES` (全程序链接时优化) 与 `DEAD_CODE_STRIPPING = YES` (无用符号裁剪)，大幅缩减产物体积并提升运行时效率。

---

## 📄 开源许可证

本项目基于 [MIT License](LICENSE) 许可证开源，仅供学习、交流与技术研究使用。音乐版权归各大唱片公司与音乐平台所有。
