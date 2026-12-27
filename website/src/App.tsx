import { useEffect, useRef, useState, type ReactNode } from 'react'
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

const ICON = 'https://raw.githubusercontent.com/golove/glMusic/main/glMusic/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png'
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
}
const FALLBACK = {
  mac: `${REPO}/releases/download/v0.4.7/glMusic.dmg`,
  android: `${REPO}/releases/download/v0.4.7/glMusic-android-v0.4.7.apk`,
  win: `${REPO}/releases/download/v0.4.5/glmusic-flutter-windows-x64-setup.exe`,
  linux: `${REPO}/releases/download/v0.4.5/glmusic-flutter-linux-amd64.deb`,
}

const THEMES: Record<string, { label: string; pink: string; orange: string }> = {
  sakura: { label: '樱花', pink: '#ff4d7e', orange: '#ff8a3d' },
  peach: { label: '蜜桃', pink: '#ff7a45', orange: '#ffb03d' },
  sea: { label: '海风', pink: '#2fb9ff', orange: '#3ddc97' },
  mint: { label: '薄荷', pink: '#2fe0b0', orange: '#7ee787' },
  matcha: { label: '抹茶', pink: '#8fce62', orange: '#d8c26a' },
  lavender: { label: '薰衣草', pink: '#b78bff', orange: '#ff8ac2' },
}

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
    const io = new IntersectionObserver(
      es => es.forEach(e => { if (e.isIntersecting) { e.target.classList.add('in'); io.unobserve(e.target) } }),
      { threshold: 0.12 },
    )
    document.querySelectorAll('.reveal').forEach(el => io.observe(el))
    return () => io.disconnect()
  }, [])
}

function usePointerGlow() {
  useEffect(() => {
    const els = document.querySelectorAll<HTMLElement>('.card,.stat,figure')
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
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M12 3v12m0 0 4.5-4.5M12 15 7.5 10.5M4 20h16" /></svg>
  ),
  github: (
    <svg viewBox="0 0 16 16" fill="currentColor" aria-hidden="true"><path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27s1.36.09 2 .27c1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8Z" /></svg>
  ),
  check: (
    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#ff4d7e" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round"><path d="m4.5 12.5 5 5 10-11" /></svg>
  ),
}

function FeatureIcon({ color, children }: { color: string; children: ReactNode }) {
  return (
    <div className="icon">
      <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke={color} strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">{children}</svg>
    </div>
  )
}

const FEATURES = [
  { wide: true, color: '#ff8a3d', title: '私人 FM 与每日推荐', body: '根据你的喜好持续探索的私人 FM、每天 30 首的每日推荐，加上歌单广场、排行榜、热门歌手与新碟上架——想听什么，打开就有。FM 在后台默默续播，不打断你正在听的歌。', path: <><circle cx="12" cy="12" r="3.2" /><path d="M12 2.5a9.5 9.5 0 1 0 9.5 9.5M18.5 2.8v4h-4" /></> },
  { color: '#ff4d7e', title: '桌面悬浮歌词', body: '独立悬浮面板常驻桌面，磨砂或全透明随你选；锁定后鼠标完全穿透，工作打游戏都不挡事。', path: <path d="M4 6h16M4 12h10M4 18h13" /> },
  { color: '#ffc400', title: '我喜欢的音乐', body: '未登录点红心先存在本地，登录后自动同步到你的云端收藏；自建歌单、播放历史一应俱全。', path: <path d="M12 20.5S3.5 15.4 3.5 9.3A4.6 4.6 0 0 1 12 6.6a4.6 4.6 0 0 1 8.5 2.7c0 6.1-8.5 11.2-8.5 11.2Z" /> },
  { color: '#00b4ff', title: '本地音乐与下载', body: '拖拽导入 MP3、FLAC、M4A 等格式，自动读取封面与歌词；在线歌曲可下载离线听，文件安安静静待在应用支持目录。', path: <path d="M12 3v11m0 0 4-4m-4 4-4-4M4 17v2.5A1.5 1.5 0 0 0 5.5 21h13A1.5 1.5 0 0 0 20 19.5V17" /> },
  { color: '#b78bff', title: '菜单栏律动', body: '状态栏三颗音符跟着真实音频频谱跳动，点开就是迷你控制器：切歌、进度、音量、桌面歌词开关都在手边。', path: <path d="M5 20V10M12 20V4M19 20v-7" /> },
  { color: '#3ddc97', title: '轻快省电', body: '普通播放 CPU 约 5%，全屏歌词约 10%。切歌无爆音、曲末自然交叉渐变，下一首提前预加载，换轨瞬间开声。', path: <><circle cx="12" cy="12" r="8.5" /><path d="M12 7v5l3.5 2" /></> },
  { color: '#ff8a3d', title: '主题与语言', body: '6 套清新主题色、深浅色外观，界面跟着封面和心情走；简体中文、繁體中文与 English 应用内即时切换。', path: <><circle cx="12" cy="12" r="3" /><path d="M12 2.8v3M12 18.2v3M2.8 12h3M18.2 12h3M5.5 5.5l2.1 2.1M16.4 16.4l2.1 2.1M18.5 5.5l-2.1 2.1M7.6 16.4l-2.1 2.1" /></> },
]

const GALLERY = [
  { src: SHOTS.fm, title: '私人 FM', note: '黑胶转盘，根据喜好持续探索' },
  { src: SHOTS.plaza, title: '歌单广场', note: '分类筛选，封面墙一目了然' },
  { src: SHOTS.charts, title: '排行榜', note: '热门歌手大图卡与编号榜单' },
  { src: SHOTS.radio, title: '电台', note: '播客与广播节目，分类探索' },
  { src: SHOTS.albums, title: '专辑墙', note: '歌手全部专辑，一眼扫完' },
  { src: SHOTS.local, title: '本地与下载', note: '导入、离线与文件大小一目了然' },
  { src: SHOTS.lyrics, title: '逐字歌词', note: '双语对照，扫光跟随演唱' },
  { src: SHOTS.source, title: '音源设置', note: '队列排序、启停与脚本导入' },
]

const FAQS = [
  { value: 'free', q: 'glMusic 是免费的吗？', a: <>免费且开源，源码在 <a href={REPO} target="_blank" rel="noopener">GitHub</a>。在线音乐内容来自你登录的网易云音乐账号，歌曲的可用性与音质以账号权益为准。</> },
  { value: 'server', q: '需要自己搭服务器吗？', a: '不需要。macOS 版内置原生 SDK 直连官方服务，开箱即用，不用再在本地跑一个 Node 服务。' },
  { value: 'gatekeeper', q: 'macOS 打开时提示无法验证开发者怎么办？', a: '在「系统设置 → 隐私与安全性」里点「仍要打开」即可；或右键应用图标选择「打开」。这是个人开发者未公证应用的常见提示。' },
  { value: 'flutter', q: 'Windows / Linux 版和 Mac 版功能一样吗？', a: 'Flutter 版以原生版的观感为基准对齐，核心听歌链路一致；桌面歌词、菜单栏律动等系统级特性是 macOS 版独有。' },
  { value: 'feedback', q: '发现问题或想要新功能？', a: <>欢迎到 <a href={`${REPO}/issues`} target="_blank" rel="noopener">GitHub Issues</a> 反馈，附上截图和复现步骤会处理得更快。</> },
]

export default function App() {
  const { dl, ver } = useRelease()
  const [theme, setTheme] = useState('sakura')
  const [tab, setTab] = useState<'features' | 'shots' | 'download' | 'github'>('features')
  const [lightbox, setLightbox] = useState<string | null>(null)
  const firstTab = useRef(true)
  useReveal()
  usePointerGlow()

  useEffect(() => {
    const t = THEMES[theme]
    document.documentElement.style.setProperty('--pink', t.pink)
    document.documentElement.style.setProperty('--orange', t.orange)
  }, [theme])

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') setLightbox(null) }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [])

  const goTab = (v: 'features' | 'shots' | 'download' | 'github') => {
    setTab(v)
    if (firstTab.current) { firstTab.current = false; return }
    if (v === 'github') { window.open(REPO, '_blank', 'noopener'); return }
    document.getElementById(v)?.scrollIntoView({ behavior: 'smooth' })
  }

  return (
    <>
      <div className="aurora" aria-hidden="true"><i /><i /><i /></div>

      <div className="nav-glass fixed left-1/2 top-3.5 z-50 h-[58px] w-[calc(100%-32px)] max-w-[1160px] -translate-x-1/2 rounded-full">
        <div className="nav-in">
          <a className="brand" href="#"><img src={ICON} alt="glMusic 图标" />glMusic</a>
          <div className="nav-links">
            <a href="#features">功能</a><a href="#lyrics">歌词</a><a href="#shots">截图</a><a href="#download">下载</a><a href="#faq">常见问题</a>
          </div>
          <GlassButton asChild size="md" className="ml-auto md:ml-0">
            <a href={REPO} target="_blank" rel="noopener">{I.github}GitHub</a>
          </GlassButton>
        </div>
      </div>

      <header className="hero wrap">
        <span className="badge"><span className="dot" /><b>macOS 原生</b> · Swift &amp; SwiftUI 打造</span>
        <h1>听歌这件事，<br />值得一个<span className="grad">原生应用</span>。</h1>
        <p className="sub">glMusic 把毛玻璃、逐字歌词和桌面悬浮歌词装进一个轻快的原生播放器——没有 Electron 的臃肿，只有打开即听的顺滑，和看着就舒服的界面。</p>
        <div className="hero-cta">
          <GlassButton asChild size="lg" material="tinted" icon={I.download} iconPosition="start" className="bg-(--pink) pr-9! text-white">
            <a href={dl.mac}>下载 macOS 版</a>
          </GlassButton>
          <GlassButton asChild size="lg" className="pr-9!">
            <a href="#download">Android / Win / Linux</a>
          </GlassButton>
        </div>
        <p className="hero-note">当前版本 {ver} · 免费开源 · <a href={`${REPO}/releases`} target="_blank" rel="noopener">全部版本与更新日志</a></p>

        <div className="theme-demo">
          <GlassTabs
            aria-label="试试 glMusic 的主题色"
            value={theme}
            onValueChange={setTheme}
            options={Object.entries(THEMES).map(([value, t]) => ({ value, label: t.label }))}
          />
          <p>拖一拖这块玻璃——这是 glMusic 的 6 套主题色，整个页面会跟着换装。</p>
        </div>

        <div className="shot-frame reveal">
          <img src={SHOTS.home} alt="glMusic 现在就听页面" fetchPriority="high" />
          <span className="chip c1">逐字歌词 <small>毫秒级同步</small></span>
          <span className="chip c2">桌面悬浮歌词 <small>锁定穿透</small></span>
          <span className="chip c3">播放 CPU 约 5% <small>实测</small></span>
        </div>

        <div className="stats reveal">
          <div className="stat"><b><em>原生</em></b><span>SwiftUI 构建，非套壳</span></div>
          <div className="stat"><b>4 <em>平台</em></b><span>macOS / Android / Win / Linux</span></div>
          <div className="stat"><b>6 <em>套主题</em></b><span>从樱花柔粉到薰衣草紫</span></div>
          <div className="stat"><b>~5<em>%</em></b><span>普通播放 CPU 占用</span></div>
        </div>
      </header>

      <main className="wrap">
        <section id="features">
          <p className="kicker">Features</p>
          <h2>该有的都有，<br />不该重的都不重。</h2>
          <p className="lead">发现、播放、歌词、资料库——一条完整的听歌链路，全部按原生应用的标准打磨。</p>
          <div className="feature-grid">
            {FEATURES.map(f => (
              <article key={f.title} className={`card reveal${f.wide ? ' wide' : ''}`}>
                <FeatureIcon color={f.color}>{f.path}</FeatureIcon>
                <h3>{f.title}</h3>
                <p>{f.body}</p>
              </article>
            ))}
          </div>
        </section>

        <section id="lyrics">
          <div className="split">
            <div className="reveal">
              <p className="kicker">Lyrics</p>
              <h2>歌词，唱到哪亮到哪。</h2>
              <p className="lead">有逐字时间轴的歌，扫光精确到每个字；只有行级歌词的歌，就老老实实整行高亮——不拿估算的进度糊弄你。</p>
              <ul className="ticks">
                <li>{I.check}<span><b>毫秒级 YRC 逐字同步</b>，长音拖拽、间奏停顿都对得上。</span></li>
                <li>{I.check}<span><b>双语对照</b>与景深虚焦，远近行层次分明。</span></li>
                <li>{I.check}<span><b>封面模糊打底</b>的沉浸背景，字号与对齐都能调。</span></li>
                <li>{I.check}<span><b>桌面歌词</b>双行排版，第二行预告下一句或显示翻译。</span></li>
              </ul>
            </div>
            <div className="shot-frame reveal">
              <img src={SHOTS.lyrics} alt="glMusic 逐字歌词页面" loading="lazy" />
            </div>
          </div>
        </section>

        <section id="shots">
          <div className="center reveal">
            <p className="kicker">Screenshots</p>
            <h2>眼见为实。</h2>
            <p className="lead">以下均为应用真实界面。点任意一张可放大查看。</p>
          </div>
          <div className="gallery">
            {GALLERY.map(g => (
              <figure key={g.title} className="reveal" onClick={() => setLightbox(g.src)}>
                <img src={g.src} alt={g.title} loading="lazy" />
                <figcaption><b>{g.title}</b>{g.note}</figcaption>
              </figure>
            ))}
          </div>
        </section>

        <section id="download">
          <div className="center reveal">
            <p className="kicker">Download</p>
            <h2>选你的平台，装上就听。</h2>
            <p className="lead">当前版本 {ver}，下载链接会自动跟随 GitHub 最新发布。</p>
          </div>
          <div className="plat">
            <article className="card reveal">
              <p className="os">macOS · 原生版</p><h3>Mac</h3>
              <p>SwiftUI 原生构建，毛玻璃与系统材质拉满。需要 macOS 15.0 或更高版本。</p>
              <GlassButton asChild size="lg" material="tinted" className="mt-5 w-full bg-(--pink) text-white">
                <a href={dl.mac}>下载 .dmg</a>
              </GlassButton>
            </article>
            <article className="card reveal">
              <p className="os">Android · 原生版</p><h3>Android</h3>
              <p>Kotlin + Jetpack Compose 原生构建，含 Media3 后台播放与桌面小组件，支持 Android 10–15（含 Android 13）。</p>
              <GlassButton asChild size="lg" material="tinted" className="mt-5 w-full bg-(--pink) text-white">
                <a href={dl.android}>下载 .apk</a>
              </GlassButton>
            </article>
            <article className="card reveal">
              <p className="os">Windows · Flutter 版</p><h3>Windows</h3>
              <p>与原生版一致的观感，安装包或免安装压缩包任选。</p>
              <GlassButton asChild size="lg" className="mt-5 w-full">
                <a href={dl.win}>下载安装包</a>
              </GlassButton>
            </article>
            <article className="card reveal">
              <p className="os">Linux · Flutter 版</p><h3>Linux</h3>
              <p>提供 .deb 安装包，另有 tar.gz 压缩包在发布页。</p>
              <GlassButton asChild size="lg" className="mt-5 w-full">
                <a href={dl.linux}>下载 .deb</a>
              </GlassButton>
            </article>
            <article className="card reveal">
              <p className="os">iOS · 开发中</p><h3>iPhone</h3>
              <p>SwiftUI 版正在打磨中，带桌面小组件与逐字歌词。源码已在 GitHub 的 glmusic-ios 分支。</p>
              <GlassButton asChild size="lg" className="mt-5 w-full">
                <a href={`${REPO}/tree/glmusic-ios`} target="_blank" rel="noopener">查看源码</a>
              </GlassButton>
            </article>
          </div>
        </section>

        <section id="more">
          <div className="two">
            <div className="reveal">
              <p className="kicker">Shortcuts</p>
              <h2>键盘党友好。</h2>
              <table className="keys"><tbody>
                <tr><td><kbd>Space</kbd></td><td>播放 / 暂停</td></tr>
                <tr><td><kbd>⌘</kbd> <kbd>→</kbd> / <kbd>←</kbd></td><td>下一首 / 上一首</td></tr>
                <tr><td><kbd>⌘</kbd> <kbd>L</kbd></td><td>打开 / 关闭全屏歌词</td></tr>
                <tr><td><kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>D</kbd></td><td>显示 / 隐藏桌面歌词</td></tr>
                <tr><td><kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>L</kbd></td><td>锁定 / 解锁桌面歌词（鼠标穿透）</td></tr>
                <tr><td><kbd>⌘</kbd> <kbd>O</kbd></td><td>导入本地音乐</td></tr>
              </tbody></table>
            </div>
            <div className="reveal" id="faq">
              <p className="kicker">FAQ</p>
              <h2>常见问题。</h2>
              <GlassAccordion variant="tiles" defaultValue={['free']} className="mt-6 w-full">
                {FAQS.map(f => (
                  <GlassAccordionItem key={f.value} value={f.value}>
                    <GlassAccordionTrigger className="px-5 py-4 text-left">{f.q}</GlassAccordionTrigger>
                    <GlassAccordionContent className="px-5 pb-5">{f.a}</GlassAccordionContent>
                  </GlassAccordionItem>
                ))}
              </GlassAccordion>
            </div>
          </div>
        </section>

        <div className="cta reveal">
          <div className="relative mx-auto mb-[22px] w-[84px]">
            <img src={ICON} alt="glMusic 图标" style={{ margin: 0 }} />
            <GlassBadge className="absolute -top-2.5 -right-4 bg-(--pink) text-white" dotColor="#ffd60a">NEW</GlassBadge>
          </div>
          <h2>下一首歌，用 glMusic 听。</h2>
          <p className="lead" style={{ margin: '0 auto 30px' }}>原生、轻快、好看——这就是它想成为的样子。</p>
          <div className="hero-cta" style={{ marginTop: 0 }}>
            <GlassButton asChild size="lg" material="tinted" icon={I.download} iconPosition="start" className="bg-(--pink) pr-9! text-white">
              <a href={dl.mac}>下载 macOS 版</a>
            </GlassButton>
            <GlassButton asChild size="lg" className="pr-9!">
              <a href={REPO} target="_blank" rel="noopener">在 GitHub 查看源码</a>
            </GlassButton>
          </div>
        </div>
      </main>

      <footer>
        <div className="wrap foot">
          <span><b style={{ color: 'var(--muted)' }}>glMusic</b> · 个人学习作品</span>
          <a href={REPO} target="_blank" rel="noopener">GitHub</a>
          <a href={`${REPO}/releases`} target="_blank" rel="noopener">发布记录</a>
          <a href="https://golove.github.io" target="_blank" rel="noopener">作者博客</a>
          <span className="sp" />
          <span>玻璃组件来自 <a href="https://github.com/bilalgursen/liquid-glass" target="_blank" rel="noopener">Liquid Glass</a>（MIT）· 与 Apple、网易云音乐无隶属关系</span>
        </div>
      </footer>

      <div className="fixed bottom-5 left-1/2 z-[60] -translate-x-1/2 md:hidden">
        <GlassTabBar
          aria-label="快捷导航"
          value={tab}
          onValueChange={goTab}
          items={[
            { value: 'features', label: '功能', icon: <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><path d="M4 6h16M4 12h16M4 18h10" /></svg> },
            { value: 'shots', label: '截图', icon: <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><rect x="3" y="5" width="18" height="14" rx="3" /><circle cx="9" cy="10" r="1.6" /><path d="m5 17 5-4 4 3 3-2 2 2" /></svg> },
            { value: 'download', label: '下载', icon: I.download },
            { value: 'github', label: '源码', icon: I.github },
          ]}
        >
          {['features', 'shots', 'download', 'github'].map(v => (
            <GlassTabBarPanel key={v} value={v} className="hidden">{v}</GlassTabBarPanel>
          ))}
        </GlassTabBar>
      </div>

      {lightbox && (
        <div id="lightbox" className="open" role="dialog" aria-label="截图放大查看" onClick={() => setLightbox(null)}>
          <img src={lightbox} alt="" />
        </div>
      )}
    </>
  )
}
