import { useEffect, useMemo, useState } from 'react'
import { GlassTabs } from '@/components/liquid-glass/glass-tabs'

type LyricsMode = 'fullscreen' | 'desktop' | 'screenshot'

type LyricLine = {
  start: number
  end: number
  text: string
  sub: string
}

const LYRIC_LINES: LyricLine[] = [
  {
    start: 0,
    end: 3.6,
    text: '耳机里的海浪穿过深夜的城市',
    sub: 'Ocean waves in my earphones drift across the midnight city',
  },
  {
    start: 3.6,
    end: 7.4,
    text: '每一个音符都落在心跳正中央',
    sub: 'Every single note lands right at the center of a heartbeat',
  },
  {
    start: 7.4,
    end: 11.2,
    text: '风吹散了冗余，只留下纯粹的回响',
    sub: 'Wind clears the clutter, leaving only pure resonance behind',
  },
  {
    start: 11.2,
    end: 15.0,
    text: '在星光亮起前，再听完这一段副歌',
    sub: 'Before the starlight fades, let us finish this chorus',
  },
]

const TOTAL_SEC = 15.0

function formatTime(sec: number) {
  const base = 68 + sec
  const mins = Math.floor(base / 60)
  const secs = (base % 60).toFixed(1).padStart(4, '0')
  return `0${mins}:${secs}`
}

export function LiveLyricsStage({
  screenshotSrc,
  onOpenLightbox,
}: {
  screenshotSrc: string
  onOpenLightbox: (src: string) => void
}) {
  const [mode, setMode] = useState<LyricsMode>('fullscreen')
  const [playing, setPlaying] = useState(true)
  const [elapsed, setElapsed] = useState(4.85)
  const [locked, setLocked] = useState(true)

  useEffect(() => {
    if (!playing || mode === 'screenshot') return
    let last = performance.now()
    let raf = 0
    const tick = (now: number) => {
      const dt = (now - last) / 1000
      last = now
      setElapsed(prev => (prev + dt) % TOTAL_SEC)
      raf = requestAnimationFrame(tick)
    }
    raf = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(raf)
  }, [playing, mode])

  const activeIndex = useMemo(() => {
    const idx = LYRIC_LINES.findIndex(l => elapsed >= l.start && elapsed < l.end)
    return idx === -1 ? 0 : idx
  }, [elapsed])

  const activeLine = LYRIC_LINES[activeIndex]
  const lineProgress = Math.min(
    100,
    Math.max(0, ((elapsed - activeLine.start) / (activeLine.end - activeLine.start)) * 100),
  )

  return (
    <section id="lyrics" className="pt-24">
      <div className="grid items-center gap-12 lg:grid-cols-[0.95fr_1.15fr] lg:gap-14">
        {/* Left Editorial Column */}
        <div className="reveal">
          <p className="kicker">LYRICS ENGINE</p>
          <h2 className="mt-3 text-[clamp(30px,4.2vw,46px)] font-extrabold leading-[1.12] tracking-[-0.03em] text-[#F8F8FA]">
            歌词，唱到哪，
            <br />
            亮到哪。
          </h2>
          <p className="mt-4 max-w-[520px] text-[16.5px] text-[#9CA0AE]">
            有 YRC 逐字时间轴的歌，扫光精确到每个字的起落与长音延展；只有行级歌词的歌，就老老实实整行高亮——绝不拿估算的假进度糊弄你。
          </p>

          <ul className="mt-7 grid gap-3.5 text-[15px] text-[#9CA0AE]">
            {[
              ['毫秒级 YRC 逐字同步', '长音拖拽、间奏停顿都稳稳对拍。'],
              ['双语对照与景深虚焦', '远近行透明度与模糊自然衰减。'],
              ['封面模糊沉浸打底', '字号、对齐与渲染方式都可精细调节。'],
              ['桌面悬浮双行歌词', '锁定鼠标穿透，工作与游戏零打扰。'],
            ].map(([title, desc]) => (
              <li key={title} className="flex items-start gap-3">
                <svg
                  width="18"
                  height="18"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2.5"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                  className="mt-1 shrink-0 text-(--accent) transition-colors duration-500"
                  aria-hidden="true"
                >
                  <path d="m4.5 12.5 5 5 10-11" />
                </svg>
                <span>
                  <b className="font-semibold text-[#F8F8FA]">{title}</b>，{desc}
                </span>
              </li>
            ))}
          </ul>

          <div className="mt-8">
            <GlassTabs
              aria-label="切换歌词引擎演示模式"
              size="md"
              value={mode}
              onValueChange={setMode}
              options={[
                { value: 'fullscreen', label: '全屏逐字扫光' },
                { value: 'desktop', label: '桌面悬浮歌词' },
                { value: 'screenshot', label: '实机截图' },
              ]}
            />
          </div>
        </div>

        {/* Right Interactive Stage */}
        <div className="reveal">
          {mode === 'fullscreen' && (
            <div
              className="relative overflow-hidden rounded-[26px] border border-white/12 bg-[#0f0f17] p-6 shadow-[0_36px_96px_rgba(0,0,0,0.68)] sm:p-8"
              style={{
                backgroundImage:
                  'radial-gradient(520px 340px at 85% 10%, color-mix(in srgb, var(--accent) 22%, transparent), transparent 65%), radial-gradient(460px 320px at 10% 90%, color-mix(in srgb, var(--accent2) 15%, transparent), transparent 65%)',
              }}
            >
              {/* Top Track Header */}
              <div className="flex items-center justify-between gap-4 border-b border-white/10 pb-4">
                <div className="flex items-center gap-3.5">
                  <div
                    className="grid size-11 shrink-0 place-items-center rounded-xl border border-white/15"
                    style={{
                      background:
                        'linear-gradient(135deg, color-mix(in srgb, var(--accent) 60%, #161622), color-mix(in srgb, var(--accent2) 45%, #0c0c12))',
                    }}
                  >
                    <div className="eq-bars">
                      <i style={{ background: '#fff', animationPlayState: playing ? 'running' : 'paused' }} />
                      <i style={{ background: '#fff', animationPlayState: playing ? 'running' : 'paused' }} />
                      <i style={{ background: '#fff', animationPlayState: playing ? 'running' : 'paused' }} />
                    </div>
                  </div>
                  <div>
                    <div className="text-[15px] font-semibold text-[#F8F8FA]">
                      夜航星 · Acoustic Session
                    </div>
                    <div className="mono-meta text-[11px] text-[#9CA0AE]">
                      YRC · 毫秒逐字时间轴
                    </div>
                  </div>
                </div>
                <span className="mono-meta rounded-full border border-white/12 bg-white/5 px-2.5 py-1 text-[11px] text-[#F8F8FA]">
                  {formatTime(elapsed)} / 03:42.0
                </span>
              </div>

              {/* 4-Line Depth-of-Field Sweep Lyrics */}
              <div className="my-7 grid gap-5">
                {LYRIC_LINES.map((line, i) => {
                  const dist = Math.abs(i - activeIndex)
                  const isActive = i === activeIndex
                  const opacity = isActive ? 1 : dist === 1 ? 0.54 : 0.28
                  const blur = isActive ? '0px' : dist === 1 ? '0.4px' : '1.4px'

                  return (
                    <button
                      key={line.start}
                      type="button"
                      onClick={() => setElapsed(line.start + 0.05)}
                      className="cursor-pointer text-left transition-all duration-500 focus:outline-none"
                      style={{ opacity, filter: `blur(${blur})` }}
                    >
                      <div
                        className="text-[20px] font-bold leading-snug tracking-[-0.02em] sm:text-[23px]"
                        style={
                          isActive
                            ? {
                                backgroundImage: `linear-gradient(90deg, #F8F8FA 0%, var(--accent2) ${Math.max(0, lineProgress - 3)}%, #F8F8FA ${lineProgress}%, rgba(248, 248, 250, 0.26) ${Math.min(100, lineProgress + 1.5)}%, rgba(248, 248, 250, 0.26) 100%)`,
                                WebkitBackgroundClip: 'text',
                                backgroundClip: 'text',
                                color: 'transparent',
                              }
                            : { color: '#F8F8FA' }
                        }
                      >
                        {line.text}
                      </div>
                      <div className="mt-1 text-[12.5px] text-[#9CA0AE]">{line.sub}</div>
                    </button>
                  )
                })}
              </div>

              {/* Scrub Bar & Controls */}
              <div className="border-t border-white/10 pt-4">
                <div className="mb-3.5 h-1.5 w-full overflow-hidden rounded-full bg-white/10">
                  <div
                    className="h-full rounded-full transition-[width] duration-75"
                    style={{
                      width: `${(elapsed / TOTAL_SEC) * 100}%`,
                      background: 'linear-gradient(90deg, var(--accent), var(--accent2))',
                    }}
                  />
                </div>
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => setPlaying(p => !p)}
                      className="inline-flex h-8 cursor-pointer items-center gap-1.5 rounded-full border border-white/15 bg-white/10 px-3.5 text-xs font-semibold text-[#F8F8FA] transition hover:bg-white/15"
                    >
                      {playing ? '暂停扫光' : '继续播放'}
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        setElapsed(0)
                        setPlaying(true)
                      }}
                      className="inline-flex h-8 cursor-pointer items-center rounded-full border border-white/10 bg-white/5 px-3 text-xs font-medium text-[#9CA0AE] transition hover:text-[#F8F8FA]"
                    >
                      从头重播
                    </button>
                  </div>
                  <span className="text-[11.5px] text-[#686D7C]">
                    点击任意歌词行可跳转测试
                  </span>
                </div>
              </div>
            </div>
          )}

          {mode === 'desktop' && (
            <div className="relative flex min-h-[396px] flex-col justify-between overflow-hidden rounded-[26px] border border-white/12 bg-[#0b0b12] p-5 shadow-[0_36px_96px_rgba(0,0,0,0.68)]">
              {/* Simulated macOS Menu Bar */}
              <div className="flex items-center justify-between rounded-xl border border-white/10 bg-black/50 px-3.5 py-2 text-[11px] text-[#9CA0AE] backdrop-blur-md">
                <div className="flex items-center gap-3 font-medium text-[#F8F8FA]">
                  <span></span>
                  <span>Xcode</span>
                  <span className="text-[#686D7C]">File</span>
                  <span className="text-[#686D7C]">Edit</span>
                </div>
                <div className="flex items-center gap-2.5">
                  <span className="flex items-center gap-1.5 rounded-full border border-white/10 bg-white/5 px-2.5 py-0.5 text-[10.5px] text-[#F8F8FA]">
                    <span className="eq-bars" style={{ height: 10 }}>
                      <i />
                      <i />
                      <i />
                    </span>
                    夜航星
                  </span>
                  <span className="mono-meta">周日 20:42</span>
                </div>
              </div>

              {/* Simulated Workspace Background */}
              <div
                className="my-4 flex flex-1 flex-col items-center justify-center rounded-2xl border border-white/6 p-5"
                style={{
                  background:
                    'radial-gradient(420px 220px at 50% 48%, color-mix(in srgb, var(--accent) 18%, transparent), rgba(14,14,22,0.85))',
                }}
              >
                <p className="mono-meta mb-3 text-[10.5px] text-[#9CA0AE]">
                  {locked ? '锁定状态 · 鼠标事件完全穿透到底层窗口' : '解锁状态 · 可自由拖拽悬浮位置与调节字号'}
                </p>

                {/* Floating Translucent Lyric Pill */}
                <div
                  className={`w-full max-w-[500px] rounded-2xl border px-6 py-4 text-center backdrop-blur-xl transition-all duration-300 ${
                    locked
                      ? 'border-white/12 bg-black/45 shadow-[0_20px_50px_rgba(0,0,0,0.55)]'
                      : 'border-(--accent)/60 bg-black/65 ring-2 ring-(--accent)/25 shadow-[0_20px_56px_rgba(0,0,0,0.65)]'
                  }`}
                >
                  <div
                    className="text-[20px] font-bold tracking-[-0.015em] sm:text-[22px]"
                    style={{
                      backgroundImage: `linear-gradient(90deg, #F8F8FA 0%, var(--accent2) ${Math.max(0, lineProgress - 4)}%, #F8F8FA ${lineProgress}%, rgba(248, 248, 250, 0.35) ${Math.min(100, lineProgress + 1.5)}%, rgba(248, 248, 250, 0.35) 100%)`,
                      WebkitBackgroundClip: 'text',
                      backgroundClip: 'text',
                      color: 'transparent',
                    }}
                  >
                    {activeLine.text}
                  </div>
                  <div className="mt-1.5 text-[12.5px] text-[#9CA0AE]">
                    {activeLine.sub}
                  </div>
                </div>
              </div>

              {/* Lock Click-Through Interactive Control */}
              <div className="flex flex-wrap items-center justify-between gap-3">
                <button
                  type="button"
                  onClick={() => setLocked(v => !v)}
                  className="inline-flex cursor-pointer items-center gap-2 rounded-full border border-white/15 bg-white/10 px-4 py-1.5 text-xs font-semibold text-[#F8F8FA] transition hover:bg-white/15"
                >
                  <span
                    className="size-2 rounded-full"
                    style={{ background: locked ? '#34D399' : 'var(--accent)' }}
                  />
                  {locked ? '锁定穿透：已开启（点此解锁）' : '已解锁拖拽（点此锁定穿透）'}
                </button>
                <span className="mono-meta text-[11px] text-[#686D7C]">
                  快捷键 ⇧⌘L 一键切换
                </span>
              </div>
            </div>
          )}

          {mode === 'screenshot' && (
            <div className="mac-window">
              <div className="mac-window-inner">
                <button
                  type="button"
                  onClick={() => onOpenLightbox(screenshotSrc)}
                  className="group relative block w-full cursor-zoom-in text-left focus:outline-none"
                  aria-label="放大查看逐字歌词实机截图"
                >
                  <img
                    src={screenshotSrc}
                    alt="glMusic macOS 逐字歌词实机截图"
                    className="w-full object-cover"
                  />
                  <span className="absolute right-4 bottom-4 rounded-full border border-white/18 bg-black/70 px-3.5 py-1.5 text-xs font-medium text-[#F8F8FA] backdrop-blur-md">
                    实机截图 · 点击放大
                  </span>
                </button>
              </div>
            </div>
          )}
        </div>
      </div>
    </section>
  )
}
