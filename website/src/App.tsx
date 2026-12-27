import { useEffect, useRef, useState } from 'react'
import { GlassButton } from '@/components/liquid-glass/glass-button'
import { GlassBadge } from '@/components/liquid-glass/glass-badge'
import { GlassTabs } from '@/components/liquid-glass/glass-tabs'
import { GlassTabBar, GlassTabBarPanel } from '@/components/liquid-glass/glass-tab-bar'
import {
  GlassAccordion,
  GlassAccordionContent,
  GlassAccordionItem,
  GlassAccordionTrigger,
} from '@/components/liquid-glass/glass-accordion'
import { HeroShowcase } from '@/components/HeroShowcase'
import { LiveLyricsStage } from '@/components/LiveLyricsStage'

const ICON =
  'https://raw.githubusercontent.com/golove/glMusic/main/glMusic/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png'
const REPO = 'https://github.com/golove/glMusic'

const SHOTS = {
  home: 'screenshots/home.jpg',
  fm: 'screenshots/fm.jpg',
  plaza: 'screenshots/plaza.jpg',
  charts: 'screenshots/charts.jpg',
  radio: 'screenshots/radio.jpg',
  albums: 'screenshots/albums.jpg',
  local: 'screenshots/local.jpg',
  lyrics: 'screenshots/lyrics.jpg',
  source: 'screenshots/source.jpg',
  androidDiscover: 'screenshots/android-discover.jpg',
  androidPlayer: 'screenshots/android-player.jpg',
  iosDiscover: 'screenshots/ios-discover.jpg',
  iosWidget: 'screenshots/ios-widget.jpg',
}

const FALLBACK = {
  mac: `${REPO}/releases/download/v0.4.7/glMusic.dmg`,
  android: `${REPO}/releases/download/v0.4.7/glMusic-android-v0.4.7.apk`,
  win: `${REPO}/releases/download/v0.4.5/glmusic-flutter-windows-x64-setup.exe`,
  linux: `${REPO}/releases/download/v0.4.5/glmusic-flutter-linux-amd64.deb`,
}

type ThemeKey = 'coral' | 'oceanMint' | 'skyBlue' | 'sageGreen' | 'lavender' | 'sunsetPeach'

type ThemeMeta = {
  label: string
  shortLabel: string
  accent: string
  accent2: string
  glow: string
}

const THEMES: Record<ThemeKey, ThemeMeta> = {
  coral: {
    label: '珊瑚绯红',
    shortLabel: '珊瑚',
    accent: '#FF3D68',
    accent2: '#FF8566',
    glow: 'rgba(255, 61, 104, 0.28)',
  },
  oceanMint: {
    label: '海风薄荷',
    shortLabel: '薄荷',
    accent: '#14C8A6',
    accent2: '#38BDF8',
    glow: 'rgba(20, 200, 166, 0.26)',
  },
  skyBlue: {
    label: '晴空蔚蓝',
    shortLabel: '蔚蓝',
    accent: '#3B82F6',
    accent2: '#38BDF8',
    glow: 'rgba(59, 130, 246, 0.26)',
  },
  sageGreen: {
    label: '鼠尾草绿',
    shortLabel: '鼠尾',
    accent: '#34D399',
    accent2: '#A3E635',
    glow: 'rgba(52, 211, 153, 0.24)',
  },
  lavender: {
    label: '薰衣草紫',
    shortLabel: '薰衣',
    accent: '#9B7BFF',
    accent2: '#F472B6',
    glow: 'rgba(155, 123, 255, 0.26)',
  },
  sunsetPeach: {
    label: '落日柑橘',
    shortLabel: '柑橘',
    accent: '#FF7A3D',
    accent2: '#FBBF24',
    glow: 'rgba(255, 122, 61, 0.26)',
  },
}

const MAC_GALLERY = [
  { src: SHOTS.fm, title: '私人 FM', note: '黑胶转盘 · 持续探索口味' },
  { src: SHOTS.plaza, title: '歌单广场', note: '分类筛选与精选封面墙' },
  { src: SHOTS.charts, title: '排行榜', note: '热门歌手与官方榜单' },
  { src: SHOTS.radio, title: '电台播客', note: '有声节目与频道分类' },
  { src: SHOTS.albums, title: '专辑墙', note: '歌手全集一览无余' },
  { src: SHOTS.local, title: '本地与下载', note: '无损导入与离线管理' },
  { src: SHOTS.lyrics, title: '逐字歌词', note: '双语对照 · 扫光同步' },
  { src: SHOTS.source, title: '音源与解灰', note: '队列排序与智能匹配' },
]

const MOBILE_GALLERY = [
  { src: SHOTS.androidDiscover, badge: 'Android 原生', title: 'Android 发现页', note: 'Compose 打造的卡片与歌单探索' },
  { src: SHOTS.androidPlayer, badge: 'Android 原生', title: 'Android 氛围播放页', note: '封面取色、逐字歌词与 Media3 控音' },
  { src: SHOTS.iosDiscover, badge: 'iOS SwiftUI', title: 'iOS 发现页', note: '与桌面端一脉相承的原生材质层次' },
  { src: SHOTS.iosWidget, badge: '桌面小组件', title: '动态桌面小组件', note: '主屏直达播放控制与红心收藏' },
]

const FAQS = [
  {
    value: 'free',
    q: 'glMusic 是免费的吗？',
    a: (
      <>
        完全免费且开源，源码托管在{' '}
        <a href={REPO} target="_blank" rel="noopener" className="text-(--accent) underline underline-offset-4">
          GitHub
        </a>
        。在线音乐内容来自你登录的网易云音乐账号，歌曲可用性与音质以账号权益为准。
      </>
    ),
  },
  {
    value: 'android',
    q: 'Android 版支持哪些系统？需要额外权限或后端吗？',
    a: 'Android 版使用 Kotlin + Jetpack Compose + Media3 原生打造，安装包仅约 5.7 MB，支持 Android 10–15（含 Android 13），同样直连官方接口、内置 Glance 桌面小组件，装上 APK 即可使用。',
  },
  {
    value: 'server',
    q: '需要自己搭 Node 服务器吗？',
    a: '不需要。macOS 与 Android 原生版均内置直连引擎，开箱即用，告别本地 Node 伴侣进程。',
  },
  {
    value: 'gatekeeper',
    q: 'macOS 首次打开提示无法验证开发者怎么办？',
    a: '前往「系统设置 → 隐私与安全性」点击「仍要打开」，或右键应用图标选择「打开」即可。这是个人开发者未公证应用的系统常规提示。',
  },
  {
    value: 'cross',
    q: 'Windows / Linux / iOS 版本进度如何？',
    a: 'Windows 与 Linux 提供对齐原生体验的 Flutter 安装包；iOS SwiftUI 版持续在 glmusic-ios 分支迭代打磨，欢迎随时查看源码。',
  },
  {
    value: 'feedback',
    q: '遇到问题或想提建议怎么联系？',
    a: (
      <>
        欢迎在{' '}
        <a href={`${REPO}/issues`} target="_blank" rel="noopener" className="text-(--accent) underline underline-offset-4">
          GitHub Issues
        </a>{' '}
        提交反馈，附上系统版本与截图会更快定位。
      </>
    ),
  },
]

function useRelease() {
  const [dl, setDl] = useState(FALLBACK)
  const [ver, setVer] = useState('v0.4.7')
  useEffect(() => {
    fetch('https://api.github.com/repos/golove/glMusic/releases/latest')
      .then(r => (r.ok ? r.json() : Promise.reject(r.status)))
      .then(rel => {
        const pick = (re: RegExp) => (rel.assets ?? []).find((a: { name: string }) => re.test(a.name))
        const mac = pick(/\.dmg$/i)
        const android = pick(/\.apk$/i)
        const win = pick(/windows.*setup\.exe$/i) ?? pick(/windows.*\.exe$/i)
        const linux = pick(/linux.*\.deb$/i)
        setDl({
          mac: mac?.browser_download_url ?? FALLBACK.mac,
          android: android?.browser_download_url ?? FALLBACK.android,
          win: win?.browser_download_url ?? FALLBACK.win,
          linux: linux?.browser_download_url ?? FALLBACK.linux,
        })
        if (rel.tag_name) setVer(rel.tag_name)
      })
      .catch(() => {})
  }, [])
  return { dl, ver }
}

function useReveal() {
  useEffect(() => {
    const els = [...document.querySelectorAll('.reveal')]
    const vh = window.innerHeight || 900
    els.forEach(el => {
      const rect = el.getBoundingClientRect()
      if (rect.top < vh * 1.15) {
        el.classList.add('in')
      }
    })
    const io = new IntersectionObserver(
      entries => {
        entries.forEach(entry => {
          if (entry.isIntersecting) {
            entry.target.classList.add('in')
            io.unobserve(entry.target)
          }
        })
      },
      { threshold: 0.02, rootMargin: '0px 0px 120px 0px' },
    )
    els.forEach(el => {
      if (!el.classList.contains('in')) io.observe(el)
    })
    return () => io.disconnect()
  }, [])
}

function usePointerGlow() {
  useEffect(() => {
    const els = document.querySelectorAll<HTMLElement>('.obs-card')
    const onMove = (e: PointerEvent) => {
      const el = e.currentTarget as HTMLElement
      const r = el.getBoundingClientRect()
      el.style.setProperty('--mx', `${e.clientX - r.left}px`)
      el.style.setProperty('--my', `${e.clientY - r.top}px`)
    }
    els.forEach(el => el.addEventListener('pointermove', onMove))
    return () => els.forEach(el => el.removeEventListener('pointermove', onMove))
  }, [])
}

const I = {
  download: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M12 3v12m0 0 4.5-4.5M12 15 7.5 10.5M4 20h16" />
    </svg>
  ),
  github: (
    <svg viewBox="0 0 16 16" fill="currentColor" aria-hidden="true">
      <path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27s1.36.09 2 .27c1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8Z" />
    </svg>
  ),
}

export default function App() {
  const { dl, ver } = useRelease()
  const [theme, setTheme] = useState<ThemeKey>('coral')
  const [shotTab, setShotTab] = useState<'macos' | 'mobile'>('macos')
  const [tab, setTab] = useState<'features' | 'shots' | 'download' | 'github'>('features')
  const [lightbox, setLightbox] = useState<string | null>(null)
  const firstTab = useRef(true)

  useReveal()
  usePointerGlow()

  useEffect(() => {
    const t = THEMES[theme]
    const root = document.documentElement
    root.style.setProperty('--accent', t.accent)
    root.style.setProperty('--accent2', t.accent2)
    root.style.setProperty('--glow', t.glow)
  }, [theme])

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setLightbox(null)
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [])

  const goTab = (v: 'features' | 'shots' | 'download' | 'github') => {
    setTab(v)
    if (firstTab.current) {
      firstTab.current = false
      return
    }
    if (v === 'github') {
      window.open(REPO, '_blank', 'noopener')
      return
    }
    document.getElementById(v)?.scrollIntoView({ behavior: 'smooth' })
  }

  return (
    <>
      {/* Ambient Obsidian Stage + Film Grain */}
      <div className="obsidian-stage" aria-hidden="true" />
      <div className="obsidian-orb orb-a" aria-hidden="true" />
      <div className="obsidian-orb orb-b" aria-hidden="true" />
      <div className="film-grain" aria-hidden="true" />

      {/* Floating Liquid-Glass Nav */}
      <nav
        aria-label="主导航"
        className="nav-pill fixed top-3.5 left-1/2 z-50 h-[54px] w-[calc(100%-28px)] max-w-[960px] -translate-x-1/2 rounded-full"
      >
        <div className="flex h-full items-center gap-4 pr-1.5 pl-3.5 sm:gap-6 sm:pl-4">
          <a href="#" className="flex shrink-0 items-center gap-2.5 text-[16.5px] font-bold tracking-tight text-[#F8F8FA]">
            <img
              src={ICON}
              alt="glMusic 图标"
              className="size-8 rounded-[9px] object-cover ring-1 ring-white/15"
            />
            <span>glMusic</span>
            <span className="mono-meta hidden rounded-full border border-white/12 bg-white/6 px-2 py-0.5 text-[10.5px] font-medium text-[#9CA0AE] sm:inline-block">
              {ver}
            </span>
          </a>

          <div className="ml-auto hidden items-center gap-6 md:flex">
            <a href="#features" className="nav-link">亮点</a>
            <a href="#lyrics" className="nav-link">歌词</a>
            <a href="#shots" className="nav-link">多端</a>
            <a href="#download" className="nav-link">下载</a>
            <a href="#faq" className="nav-link">问答</a>
          </div>

          <GlassButton asChild size="sm" className="ml-auto md:ml-1">
            <a href={REPO} target="_blank" rel="noopener">
              {I.github}
              <span>GitHub</span>
            </a>
          </GlassButton>
        </div>
      </nav>

      {/* Hero Stage */}
      <header className="mx-auto w-full max-w-[1180px] px-5 pt-[112px] pb-8 text-center sm:px-6 sm:pt-[124px]">
        <div className="inline-flex items-center gap-2.5 rounded-full border border-white/12 bg-white/[0.04] px-3.5 py-1.5 text-[12.5px] text-[#9CA0AE] backdrop-blur-md">
          <span className="eq-bars" aria-hidden="true">
            <i />
            <i />
            <i />
          </span>
          <span>
            <b className="font-semibold text-[#F8F8FA]">全平台原生音乐播放器</b>
            <span className="mx-1.5 text-white/25">·</span>
            <span className="mono-meta">{ver}</span>
          </span>
        </div>

        <h1 className="mx-auto mt-7 max-w-[820px] text-[clamp(38px,6.8vw,74px)] leading-[1.08] font-extrabold tracking-[-0.035em] text-[#F8F8FA]">
          听歌这件事，
          <br />
          值得一个<span className="luminous-accent">原生应用</span>。
        </h1>

        <p className="mx-auto mt-5 max-w-[660px] text-[clamp(15.5px,2vw,18.5px)] leading-relaxed text-[#9CA0AE]">
          macOS SwiftUI 与 Android Compose / Media3 双旗舰原生打造，并延伸至 iOS、Windows 与 Linux。把毛玻璃材质、毫秒逐字歌词与低功耗播放装进真正轻快的桌面与掌心。
        </p>

        {/* Dual Primary CTAs */}
        <div className="mt-8 flex flex-wrap items-center justify-center gap-3.5">
          <GlassButton
            asChild
            size="lg"
            material="tinted"
            icon={I.download}
            iconPosition="start"
            className="bg-(--accent) text-white"
          >
            <a href={dl.mac}>下载 macOS 版 (.dmg)</a>
          </GlassButton>
          <GlassButton
            asChild
            size="lg"
            icon={I.download}
            iconPosition="start"
          >
            <a href={dl.android}>下载 Android 版 (5.7 MB)</a>
          </GlassButton>
        </div>

        <p className="mt-4 text-[13px] leading-relaxed text-[#686D7C]">
          当前版本 <span className="mono-meta text-[#9CA0AE]">{ver}</span> · 开源免费 ·{' '}
          <a href="#download" className="whitespace-nowrap text-[#9CA0AE] underline decoration-white/25 underline-offset-4 hover:text-white">
            查看全部 5 个平台 ↓
          </a>{' '}
          ·{' '}
          <a
            href={`${REPO}/releases`}
            target="_blank"
            rel="noopener"
            className="whitespace-nowrap text-[#9CA0AE] underline decoration-white/25 underline-offset-4 hover:text-white"
          >
            更新日志
          </a>
        </p>

        {/* Theme Switcher */}
        <div className="mt-9 flex w-full flex-col items-center gap-2.5">
          <div className="no-scrollbar flex max-w-full justify-center overflow-x-auto py-0.5">
            <GlassTabs
              aria-label="切换 6 套原生主题色"
              size="md"
              value={theme}
              onValueChange={setTheme}
              options={(Object.keys(THEMES) as ThemeKey[]).map(key => ({
                value: key,
                'aria-label': THEMES[key].label,
                label: (
                  <>
                    <span className="sm:hidden">{THEMES[key].shortLabel}</span>
                    <span className="hidden sm:inline">{THEMES[key].label}</span>
                  </>
                ),
              }))}
            />
          </div>
          <p className="text-[12.5px] text-[#686D7C]">
            轻触切换 6 套原生主题，整页实时换装
          </p>
        </div>

        {/* Multi-Device Showcase */}
        <HeroShowcase
          macSrc={SHOTS.home}
          androidPlayerSrc={SHOTS.androidPlayer}
          androidDiscoverSrc={SHOTS.androidDiscover}
          onOpenLightbox={setLightbox}
        />

        {/* Minimal Telemetry Strip */}
        <div className="reveal mt-10 border-y border-white/10 py-5">
          <div className="grid grid-cols-2 gap-y-4 sm:grid-cols-3 lg:grid-cols-5">
            {[
              ['5', '平台原生覆盖'],
              ['~5%', '播放 CPU 占用'],
              ['5.7 MB', 'Android 原生 APK'],
              ['6 套', '实时氛围主题'],
              ['0', '外部后端依赖'],
            ].map(([val, label]) => (
              <div
                key={label}
                className="flex flex-col items-center justify-center px-3 lg:border-r lg:border-white/8 lg:last:border-r-0"
              >
                <span className="tabular text-[22px] font-bold tracking-tight text-[#F8F8FA]">
                  {val}
                </span>
                <span className="mt-0.5 text-[12.5px] text-[#9CA0AE]">{label}</span>
              </div>
            ))}
          </div>
        </div>
      </header>

      <main className="mx-auto w-full max-w-[1180px] px-5 sm:px-6">
        {/* Interactive Live Lyrics Stage */}
        <LiveLyricsStage screenshotSrc={SHOTS.lyrics} onOpenLightbox={setLightbox} />

        {/* Asymmetric Editorial Bento Grid */}
        <section id="features" className="pt-28">
          <div className="reveal">
            <p className="kicker">CAPABILITIES</p>
            <h2 className="mt-3 text-[clamp(30px,4.2vw,46px)] font-extrabold leading-[1.12] tracking-[-0.03em] text-[#F8F8FA]">
              该有的都有，
              <br />
              不该重的都不重。
            </h2>
            <p className="mt-3.5 max-w-[600px] text-[16.5px] text-[#9CA0AE]">
              发现、播放、歌词、资料库——一条完整的 Hi-Fi 听歌链路，全部按照原生系统材质与低功耗标准打磨。
            </p>
          </div>

          <div className="mt-11 grid grid-cols-1 gap-4 md:grid-cols-2 lg:grid-cols-6">
            {/* Card 1 (span 4): Private FM + Daily + Plaza */}
            <article className="obs-card reveal p-6 sm:p-7 lg:col-span-4">
              <div className="grid h-full items-center gap-6 sm:grid-cols-[1.05fr_0.95fr]">
                <div className="flex flex-col">
                  <div className="flex items-center gap-2.5">
                    <div className="vinyl-spin relative grid size-9 shrink-0 place-items-center rounded-full border border-white/20 bg-gradient-to-tr from-[#14141d] via-[#262636] to-[#111118]">
                      <span
                        className="size-2.5 rounded-full"
                        style={{ background: 'var(--accent)', boxShadow: '0 0 10px var(--glow)' }}
                      />
                    </div>
                    <span className="mono-meta text-[11px] text-[#9CA0AE]">DISCOVER · FM</span>
                  </div>
                  <h3 className="mt-4 text-[20px] font-bold tracking-tight text-[#F8F8FA]">
                    私人 FM · 每日推荐 · 歌单广场
                  </h3>
                  <p className="mt-2.5 text-[14.5px] leading-relaxed text-[#9CA0AE]">
                    私人 FM 根据你的红心品味默默续播，每日 30 首、歌单广场、排行榜与新碟上架一应俱全，不打断当前队列。
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() => setLightbox(SHOTS.fm)}
                  className="group relative cursor-zoom-in overflow-hidden rounded-xl border border-white/12 bg-black/50 text-left focus:outline-none"
                  aria-label="放大查看私人 FM 截图"
                >
                  <img
                    src={SHOTS.fm}
                    alt="glMusic 私人 FM 界面"
                    loading="lazy"
                    className="aspect-[16/10] w-full object-cover object-top transition-transform duration-300 group-hover:scale-[1.03]"
                  />
                  <span className="absolute right-2.5 bottom-2.5 rounded-full border border-white/15 bg-black/70 px-2.5 py-0.5 text-[10.5px] text-[#F8F8FA] backdrop-blur-md">
                    私人 FM 实机
                  </span>
                </button>
              </div>
            </article>

            {/* Card 2 (span 2): Speed & Footprint */}
            <article className="obs-card reveal flex flex-col justify-between p-6 sm:p-7 lg:col-span-2">
              <div>
                <span className="mono-meta text-[11px] text-(--accent)">EFFICIENCY</span>
                <h3 className="mt-2 text-[20px] font-bold tracking-tight text-[#F8F8FA]">
                  极速轻快，告别套壳
                </h3>
                <p className="mt-2 text-[14px] text-[#9CA0AE]">
                  下一首提前预加载，曲末自然交叉渐变，切歌零爆音。
                </p>
              </div>
              <div className="mt-5 grid grid-cols-3 gap-2 border-t border-white/10 pt-4">
                <div>
                  <div className="tabular text-[22px] font-extrabold text-[#F8F8FA]">~5%</div>
                  <div className="text-[11px] text-[#686D7C]">macOS CPU</div>
                </div>
                <div>
                  <div className="tabular text-[22px] font-extrabold text-[#F8F8FA]">455ms</div>
                  <div className="text-[11px] text-[#686D7C]">Android 冷启</div>
                </div>
                <div>
                  <div className="tabular text-[22px] font-extrabold text-(--accent)">5.7MB</div>
                  <div className="text-[11px] text-[#686D7C]">APK 体积</div>
                </div>
              </div>
            </article>

            {/* Card 3 (span 2): Multi-Source & Unblock Pipeline */}
            <article className="obs-card reveal flex flex-col justify-between p-6 sm:p-7 lg:col-span-2">
              <div>
                <span className="mono-meta text-[11px] text-[#9CA0AE]">AUDIO PIPELINE</span>
                <h3 className="mt-2 text-[20px] font-bold tracking-tight text-[#F8F8FA]">
                  智能解灰与多音源
                </h3>
                <p className="mt-2 text-[14px] text-[#9CA0AE]">
                  灰歌自动按优先级接力匹配，也支持自定义队列与脚本扩展。
                </p>
              </div>
              <div className="mt-5 grid gap-2">
                {[
                  ['01', '官方无损直连', '#34D399'],
                  ['02', '酷我智能匹配', 'var(--accent)'],
                  ['03', '外链探测通道', '#38BDF8'],
                  ['04', 'GD 音乐台兜底', '#FBBF24'],
                ].map(([idx, name, dot]) => (
                  <div
                    key={idx}
                    className="flex items-center justify-between rounded-xl border border-white/8 bg-white/[0.03] px-3 py-2 text-[12.5px]"
                  >
                    <div className="flex items-center gap-2.5">
                      <span className="mono-meta text-[10.5px] text-[#686D7C]">{idx}</span>
                      <span className="font-medium text-[#F8F8FA]">{name}</span>
                    </div>
                    <span
                      className="size-2 rounded-full"
                      style={{ background: dot, boxShadow: `0 0 8px ${dot}` }}
                    />
                  </div>
                ))}
              </div>
            </article>

            {/* Card 4 (span 4): Local Library + Offline + Widgets */}
            <article className="obs-card reveal p-6 sm:p-7 lg:col-span-4">
              <div className="grid h-full items-center gap-6 sm:grid-cols-[1.15fr_0.85fr]">
                <div>
                  <span className="mono-meta text-[11px] text-[#9CA0AE]">LIBRARY & WIDGETS</span>
                  <h3 className="mt-2 text-[20px] font-bold tracking-tight text-[#F8F8FA]">
                    本地音乐库 · 离线下载 · 桌面小组件
                  </h3>
                  <p className="mt-2.5 text-[14.5px] leading-relaxed text-[#9CA0AE]">
                    拖拽导入即刻扫描封面与内嵌歌词，在线曲库可一键下载离线收听；移动端支持原生 Glance 与 iOS 桌面小组件，抬手即控播放。
                  </p>
                  <div className="mt-4 flex flex-wrap gap-1.5">
                    {['FLAC', 'ALAC', 'MP3', 'M4A', 'WAV', 'OPUS'].map(fmt => (
                      <span
                        key={fmt}
                        className="mono-meta rounded-md border border-white/12 bg-white/[0.045] px-2.5 py-1 text-[11px] font-semibold text-[#F8F8FA]"
                      >
                        {fmt}
                      </span>
                    ))}
                  </div>
                </div>
                <button
                  type="button"
                  onClick={() => setLightbox(SHOTS.iosWidget)}
                  className="group relative mx-auto w-full max-w-[200px] cursor-zoom-in overflow-hidden rounded-2xl border border-white/12 bg-black/50 text-left focus:outline-none"
                  aria-label="放大查看桌面小组件截图"
                >
                  <img
                    src={SHOTS.iosWidget}
                    alt="glMusic 桌面小组件"
                    loading="lazy"
                    className="aspect-[4/3] w-full object-cover object-top transition-transform duration-300 group-hover:scale-[1.03]"
                  />
                  <span className="absolute right-2 bottom-2 rounded-full border border-white/15 bg-black/75 px-2.5 py-0.5 text-[10.5px] text-[#F8F8FA] backdrop-blur-md">
                    桌面小组件
                  </span>
                </button>
              </div>
            </article>

            {/* Card 5 (span 3): Menu bar visualizer & Desktop Floating Lyrics */}
            <article className="obs-card reveal flex flex-col justify-between p-6 sm:p-7 lg:col-span-3">
              <div>
                <span className="mono-meta text-[11px] text-[#9CA0AE]">SYSTEM INTEGRATION</span>
                <h3 className="mt-2 text-[20px] font-bold tracking-tight text-[#F8F8FA]">
                  菜单栏律动 &amp; 桌面悬浮歌词
                </h3>
                <p className="mt-2 text-[14.5px] text-[#9CA0AE]">
                  状态栏音符跟随真实音频频谱跃动，点开就是迷你控制器；悬浮歌词支持全透明与锁定穿透。
                </p>
              </div>
              <div className="mt-5 flex items-center justify-between rounded-2xl border border-white/12 bg-black/45 px-4 py-3">
                <div className="flex items-center gap-3">
                  <span className="eq-bars" aria-hidden="true">
                    <i />
                    <i />
                    <i />
                  </span>
                  <span className="text-[13px] font-medium text-[#F8F8FA]">
                    正在播放 · 夜航星
                  </span>
                </div>
                <div className="flex items-center gap-2 text-[#9CA0AE]" aria-hidden="true">
                  <span className="grid size-7 place-items-center rounded-full border border-white/10 bg-white/5 text-xs">
                    ‹‹
                  </span>
                  <span className="grid size-7 place-items-center rounded-full bg-(--accent) text-xs font-bold text-white">
                    ▶
                  </span>
                  <span className="grid size-7 place-items-center rounded-full border border-white/10 bg-white/5 text-xs">
                    ››
                  </span>
                </div>
              </div>
            </article>

            {/* Card 6 (span 3): Direct NetEase Cloud Sync */}
            <article className="obs-card reveal flex flex-col justify-between p-6 sm:p-7 lg:col-span-3">
              <div>
                <span className="mono-meta text-[11px] text-[#9CA0AE]">ZERO BACKEND</span>
                <h3 className="mt-2 text-[20px] font-bold tracking-tight text-[#F8F8FA]">
                  直连网易云 · 扫码同步歌单
                </h3>
                <p className="mt-2 text-[14.5px] text-[#9CA0AE]">
                  无需部署外部 Node 服务，扫码即可同步你的自建歌单、收藏歌单与「我喜欢的音乐」，离线本地红心自动合并。
                </p>
              </div>
              <div className="mt-5 flex flex-wrap gap-2">
                {['扫码快速登录', '零 Node 进程', '我喜欢的音乐同步', '6 套实时主题'].map(tag => (
                  <span
                    key={tag}
                    className="rounded-full border border-white/10 bg-white/[0.04] px-3 py-1 text-[12px] text-[#F8F8FA]"
                  >
                    {tag}
                  </span>
                ))}
              </div>
            </article>
          </div>
        </section>

        {/* Multi-Platform Screenshot Gallery */}
        <section id="shots" className="pt-28">
          <div className="reveal flex flex-col items-center text-center">
            <p className="kicker">SCREENSHOTS</p>
            <h2 className="mt-3 text-[clamp(30px,4.2vw,46px)] font-extrabold leading-[1.12] tracking-[-0.03em] text-[#F8F8FA]">多端真机，眼见为实。</h2>
            <p className="mt-3 max-w-[560px] text-[16px] text-[#9CA0AE]">
              每一张均来自真实桌面与移动端实机界面，点击任意画面可放大细看。
            </p>
            <div className="mt-7">
              <GlassTabs
                aria-label="切换桌面端与移动端截图画廊"
                size="md"
                value={shotTab}
                onValueChange={setShotTab}
                options={[
                  { value: 'macos', label: 'macOS 桌面端 (8)' },
                  { value: 'mobile', label: 'Android & iOS 移动端 (4)' },
                ]}
              />
            </div>
          </div>

          {shotTab === 'macos' ? (
            <div className="mt-10 grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
              {MAC_GALLERY.map(g => (
                <figure
                  key={g.title}
                  className="shot-card"
                  onClick={() => setLightbox(g.src)}
                >
                  <img
                    src={g.src}
                    alt={g.title}
                    loading="lazy"
                    className="aspect-[16/10] w-full object-cover"
                  />
                  <figcaption className="border-t border-white/8 px-4 py-3 text-[13.5px]">
                    <div className="font-semibold text-[#F8F8FA]">{g.title}</div>
                    <div className="mt-0.5 text-[12.5px] text-[#9CA0AE]">{g.note}</div>
                  </figcaption>
                </figure>
              ))}
            </div>
          ) : (
            <div className="mt-10 grid grid-cols-1 gap-6 sm:grid-cols-2 lg:grid-cols-4">
              {MOBILE_GALLERY.map(m => (
                <div
                  key={m.title}
                  className="obs-card flex flex-col items-center p-5 text-center"
                >
                  <button
                    type="button"
                    onClick={() => setLightbox(m.src)}
                    className="phone-frame w-[196px] cursor-zoom-in text-left focus:outline-none"
                    aria-label={`放大查看 ${m.title}`}
                  >
                    <div className="phone-screen">
                      <div className="phone-notch" aria-hidden="true" />
                      <img
                        src={m.src}
                        alt={m.title}
                        loading="lazy"
                        className="aspect-[9/19.5] w-full object-cover"
                      />
                    </div>
                  </button>
                  <span className="mono-meta mt-4 rounded-full border border-white/12 bg-white/5 px-2.5 py-0.5 text-[10.5px] text-(--accent)">
                    {m.badge}
                  </span>
                  <div className="mt-2 text-[15.5px] font-semibold text-[#F8F8FA]">
                    {m.title}
                  </div>
                  <p className="mt-1 text-[13px] text-[#9CA0AE]">{m.note}</p>
                </div>
              ))}
            </div>
          )}
        </section>

        {/* Precision Multi-Platform Download Matrix */}
        <section id="download" className="pt-28">
          <div className="reveal text-center">
            <p className="kicker">DOWNLOAD</p>
            <h2 className="mt-3 text-[clamp(30px,4.2vw,46px)] font-extrabold leading-[1.12] tracking-[-0.03em] text-[#F8F8FA]">选你的平台，装上就听。</h2>
            <p className="mt-3 text-[16px] text-[#9CA0AE]">
              当前版本 <span className="mono-meta text-[#F8F8FA]">{ver}</span>，链接自动同步 GitHub 最新发布。
            </p>
          </div>

          {/* Flagship Row (2 Columns) */}
          <div className="mt-10 grid grid-cols-1 gap-5 md:grid-cols-2">
            <article className="obs-card flagship reveal flex flex-col justify-between p-7 sm:p-8">
              <div>
                <div className="flex items-center justify-between gap-2">
                  <span className="mono-meta text-[11.5px] font-semibold text-(--accent)">
                    MACOS · SWIFTUI 原生旗舰
                  </span>
                  <span className="mono-meta rounded-full border border-white/15 bg-white/6 px-2.5 py-0.5 text-[11px] text-[#F8F8FA]">
                    {ver}
                  </span>
                </div>
                <h3 className="mt-3 text-[26px] font-bold tracking-tight text-[#F8F8FA]">
                  macOS 桌面端
                </h3>
                <p className="mt-2.5 text-[15px] leading-relaxed text-[#9CA0AE]">
                  原生 SwiftUI 构建，融合液态毛玻璃材质、菜单栏律动与桌面悬浮歌词，播放功耗低至约 5%。
                </p>
                <div className="mt-5 flex flex-wrap gap-2">
                  {['macOS 15+', 'Apple Silicon / Intel', '~9.4 MB'].map(spec => (
                    <span
                      key={spec}
                      className="mono-meta rounded-full border border-white/12 bg-white/[0.045] px-3 py-1 text-[11px] text-[#F8F8FA]"
                    >
                      {spec}
                    </span>
                  ))}
                </div>
              </div>
              <div className="mt-7">
                <GlassButton
                  asChild
                  size="lg"
                  material="tinted"
                  icon={I.download}
                  iconPosition="start"
                  className="w-full bg-(--accent) text-white"
                >
                  <a href={dl.mac}>下载 .dmg</a>
                </GlassButton>
              </div>
            </article>

            <article className="obs-card flagship reveal flex flex-col justify-between p-7 sm:p-8">
              <div>
                <div className="flex items-center justify-between gap-2">
                  <span className="mono-meta text-[11.5px] font-semibold text-(--accent)">
                    ANDROID · KOTLIN + COMPOSE 原生
                  </span>
                  <span className="mono-meta rounded-full border border-white/15 bg-white/6 px-2.5 py-0.5 text-[11px] text-[#F8F8FA]">
                    {ver}
                  </span>
                </div>
                <h3 className="mt-3 text-[26px] font-bold tracking-tight text-[#F8F8FA]">
                  Android 移动端
                </h3>
                <p className="mt-2.5 text-[15px] leading-relaxed text-[#9CA0AE]">
                  Jetpack Compose + Media3 媒体内核，配备动态封面取色氛围页、逐字歌词与 Glance 桌面小组件。
                </p>
                <div className="mt-5 flex flex-wrap gap-2">
                  {['Android 10–15', '含 Android 13', '5.7 MB', 'Glance 小组件'].map(spec => (
                    <span
                      key={spec}
                      className="mono-meta rounded-full border border-white/12 bg-white/[0.045] px-3 py-1 text-[11px] text-[#F8F8FA]"
                    >
                      {spec}
                    </span>
                  ))}
                </div>
              </div>
              <div className="mt-7">
                <GlassButton
                  asChild
                  size="lg"
                  material="tinted"
                  icon={I.download}
                  iconPosition="start"
                  className="w-full bg-(--accent) text-white"
                >
                  <a href={dl.android}>下载 .apk</a>
                </GlassButton>
              </div>
            </article>
          </div>

          {/* Companion Row (3 Columns) */}
          <div className="mt-5 grid grid-cols-1 gap-4 md:grid-cols-3">
            <article className="obs-card reveal flex flex-col justify-between p-6">
              <div>
                <span className="mono-meta text-[11px] text-[#686D7C]">WINDOWS · FLUTTER</span>
                <h3 className="mt-2 text-[20px] font-bold text-[#F8F8FA]">Windows</h3>
                <p className="mt-2 text-[14px] text-[#9CA0AE]">
                  对齐原生端视觉规范与核心听歌链路，开箱安装即用。
                </p>
              </div>
              <GlassButton asChild size="md" className="mt-6 w-full">
                <a href={dl.win}>下载安装包 .exe</a>
              </GlassButton>
            </article>

            <article className="obs-card reveal flex flex-col justify-between p-6">
              <div>
                <span className="mono-meta text-[11px] text-[#686D7C]">LINUX · FLUTTER</span>
                <h3 className="mt-2 text-[20px] font-bold text-[#F8F8FA]">Linux</h3>
                <p className="mt-2 text-[14px] text-[#9CA0AE]">
                  提供 .deb 安装包，发布页亦附带绿色 tar.gz 压缩包。
                </p>
              </div>
              <GlassButton asChild size="md" className="mt-6 w-full">
                <a href={dl.linux}>下载 .deb</a>
              </GlassButton>
            </article>

            <article className="obs-card reveal flex flex-col justify-between p-6">
              <div>
                <span className="mono-meta text-[11px] text-[#686D7C]">IOS · SWIFTUI</span>
                <h3 className="mt-2 text-[20px] font-bold text-[#F8F8FA]">iPhone / iPad</h3>
                <p className="mt-2 text-[14px] text-[#9CA0AE]">
                  SwiftUI 原生持续打磨，带桌面小组件与逐字歌词体验。
                </p>
              </div>
              <GlassButton asChild size="md" className="mt-6 w-full">
                <a href={`${REPO}/tree/glmusic-ios`} target="_blank" rel="noopener">
                  查看 glmusic-ios 源码
                </a>
              </GlassButton>
            </article>
          </div>
        </section>

        {/* Shortcuts + FAQ */}
        <section id="more" className="pt-28">
          <div className="grid gap-12 lg:grid-cols-2 lg:gap-14">
            <div className="reveal">
              <p className="kicker">SHORTCUTS</p>
              <h2 className="mt-3 text-[clamp(30px,4.2vw,46px)] font-extrabold leading-[1.12] tracking-[-0.03em] text-[#F8F8FA]">键盘党友好。</h2>
              <table className="mt-7 w-full border-collapse">
                <tbody>
                  {[
                    [<kbd key="sp">Space</kbd>, '播放 / 暂停'],
                    [
                      <span key="skip" className="inline-flex items-center gap-1">
                        <kbd>⌘</kbd> <kbd>→</kbd> / <kbd>←</kbd>
                      </span>,
                      '下一首 / 上一首',
                    ],
                    [
                      <span key="lyr" className="inline-flex items-center gap-1">
                        <kbd>⌘</kbd> <kbd>L</kbd>
                      </span>,
                      '打开 / 关闭全屏歌词',
                    ],
                    [
                      <span key="desk" className="inline-flex items-center gap-1">
                        <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>D</kbd>
                      </span>,
                      '显示 / 隐藏桌面歌词',
                    ],
                    [
                      <span key="lock" className="inline-flex items-center gap-1">
                        <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>L</kbd>
                      </span>,
                      '锁定 / 解锁桌面歌词（鼠标穿透）',
                    ],
                    [
                      <span key="imp" className="inline-flex items-center gap-1">
                        <kbd>⌘</kbd> <kbd>O</kbd>
                      </span>,
                      '导入本地音乐',
                    ],
                  ].map(([keys, desc], idx) => (
                    <tr key={idx} className="border-b border-white/10">
                      <td className="w-[156px] py-3.5 pr-3">{keys}</td>
                      <td className="py-3.5 text-[14.5px] text-[#9CA0AE]">{desc}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="reveal" id="faq">
              <p className="kicker">FAQ</p>
              <h2 className="mt-3 text-[clamp(30px,4.2vw,46px)] font-extrabold leading-[1.12] tracking-[-0.03em] text-[#F8F8FA]">常见问题。</h2>
              <GlassAccordion variant="tiles" defaultValue={['free']} className="mt-7 w-full">
                {FAQS.map(f => (
                  <GlassAccordionItem key={f.value} value={f.value}>
                    <GlassAccordionTrigger className="px-5 py-4 text-left text-[15.5px] font-semibold">
                      {f.q}
                    </GlassAccordionTrigger>
                    <GlassAccordionContent className="px-5 pb-5 text-[14.5px] leading-relaxed text-[#9CA0AE]">
                      {f.a}
                    </GlassAccordionContent>
                  </GlassAccordionItem>
                ))}
              </GlassAccordion>
            </div>
          </div>
        </section>

        {/* Dramatic Closing CTA */}
        <section className="pt-24">
          <div
            className="reveal relative overflow-hidden rounded-[30px] border border-white/14 px-6 py-14 text-center sm:px-10 sm:py-16"
            style={{
              background:
                'radial-gradient(640px 360px at 50% 0%, color-mix(in srgb, var(--accent) 22%, transparent), transparent 72%), linear-gradient(155deg, rgba(255,255,255,0.06), rgba(255,255,255,0.018))',
              boxShadow: 'inset 0 1px 0 rgba(255,255,255,0.2), 0 36px 96px rgba(0,0,0,0.65)',
            }}
          >
            <div className="relative mx-auto mb-6 w-[84px]">
              <img
                src={ICON}
                alt="glMusic 图标"
                className="size-[84px] rounded-[22px] object-cover shadow-[0_18px_44px_rgba(0,0,0,0.55)] ring-1 ring-white/20"
              />
              <GlassBadge
                className="absolute -top-2.5 -right-5 bg-(--accent) text-white"
                dotColor="#ffd60a"
              >
                {ver}
              </GlassBadge>
            </div>

            <h2 className="mx-auto max-w-[600px] text-[clamp(28px,4vw,42px)] font-extrabold tracking-[-0.03em] text-[#F8F8FA]">
              下一首歌，用 glMusic 听。
            </h2>
            <p className="mx-auto mt-3 max-w-[520px] text-[16px] text-[#9CA0AE]">
              原生、轻快、纯粹——桌面与掌心的音乐体验本该如此。
            </p>

            <div className="mt-8 flex flex-wrap items-center justify-center gap-3.5">
              <GlassButton
                asChild
                size="lg"
                material="tinted"
                icon={I.download}
                iconPosition="start"
                className="bg-(--accent) text-white"
              >
                <a href={dl.mac}>下载 macOS 版</a>
              </GlassButton>
              <GlassButton
                asChild
                size="lg"
                icon={I.download}
                iconPosition="start"
              >
                <a href={dl.android}>下载 Android 版</a>
              </GlassButton>
              <GlassButton asChild size="lg">
                <a href={REPO} target="_blank" rel="noopener">
                  {I.github}
                  <span>GitHub</span>
                </a>
              </GlassButton>
            </div>
          </div>
        </section>
      </main>

      {/* Footer */}
      <footer className="mt-20 border-t border-white/10 py-10 text-[13px] text-[#686D7C]">
        <div className="mx-auto flex w-full max-w-[1180px] flex-wrap items-center gap-x-6 gap-y-3 px-5 sm:px-6">
          <span>
            <b className="font-semibold text-[#9CA0AE]">glMusic</b> · 个人开源作品
          </span>
          <a href={REPO} target="_blank" rel="noopener" className="text-[#9CA0AE] hover:text-white">
            GitHub
          </a>
          <a href={`${REPO}/releases`} target="_blank" rel="noopener" className="text-[#9CA0AE] hover:text-white">
            发布记录
          </a>
          <a href="https://golove.github.io" target="_blank" rel="noopener" className="text-[#9CA0AE] hover:text-white">
            作者博客
          </a>
          <span className="hidden flex-1 sm:inline" />
          <span>
            玻璃材质来自{' '}
            <a
              href="https://github.com/bilalgursen/liquid-glass"
              target="_blank"
              rel="noopener"
              className="text-[#9CA0AE] hover:text-white"
            >
              Liquid Glass
            </a>
            （MIT）· 与 Apple、网易云音乐无隶属关系
          </span>
        </div>
      </footer>

      {/* Mobile Bottom GlassTabBar */}
      <div className="fixed bottom-4 left-1/2 z-[60] -translate-x-1/2 md:hidden">
        <GlassTabBar
          aria-label="快捷导航"
          value={tab}
          onValueChange={goTab}
          items={[
            {
              value: 'features',
              label: '亮点',
              icon: (
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
                  <path d="M4 6h16M4 12h16M4 18h10" />
                </svg>
              ),
            },
            {
              value: 'shots',
              label: '多端',
              icon: (
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                  <rect x="3" y="5" width="18" height="14" rx="3" />
                  <circle cx="9" cy="10" r="1.6" />
                  <path d="m5 17 5-4 4 3 3-2 2 2" />
                </svg>
              ),
            },
            { value: 'download', label: '下载', icon: I.download },
            { value: 'github', label: '源码', icon: I.github },
          ]}
        >
          {(['features', 'shots', 'download', 'github'] as const).map(v => (
            <GlassTabBarPanel key={v} value={v} className="hidden">
              {v}
            </GlassTabBarPanel>
          ))}
        </GlassTabBar>
      </div>

      {/* Lightbox */}
      {lightbox && (
        <div
          className="lightbox-backdrop"
          role="dialog"
          aria-label="截图放大查看"
          onClick={() => setLightbox(null)}
        >
          <img src={lightbox} alt="glMusic 放大截图" />
        </div>
      )}
    </>
  )
}
