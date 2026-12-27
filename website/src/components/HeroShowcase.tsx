import { useState } from 'react'

type HeroShowcaseProps = {
  macSrc: string
  androidPlayerSrc: string
  androidDiscoverSrc: string
  onOpenLightbox: (src: string) => void
}

export function HeroShowcase({
  macSrc,
  androidPlayerSrc,
  androidDiscoverSrc,
  onOpenLightbox,
}: HeroShowcaseProps) {
  const [androidView, setAndroidView] = useState<'player' | 'discover'>('player')
  const androidSrc = androidView === 'player' ? androidPlayerSrc : androidDiscoverSrc

  return (
    <div className="relative mx-auto mt-10 max-w-[1000px] pb-4 min-[860px]:pb-10">
      {/* macOS Translucent Window Frame (home.jpg already includes native macOS window chrome) */}
      <div className="mac-window">
        <div className="mac-window-inner">
          <button
            type="button"
            onClick={() => onOpenLightbox(macSrc)}
            className="block w-full cursor-zoom-in overflow-hidden bg-[#0a0a10] text-left focus:outline-none"
            aria-label="放大查看 glMusic macOS 界面截图"
          >
            <img
              src={macSrc}
              alt="glMusic macOS SwiftUI 现在就听页面"
              fetchPriority="high"
              className="aspect-[16/10] w-full object-cover"
            />
          </button>
        </div>
      </div>

      {/* Android Titanium Phone Frame: overlapping bottom-right on >= 860px, centered stacked below on mobile */}
      <div className="mx-auto mt-6 w-[212px] min-[860px]:absolute min-[860px]:right-4 min-[860px]:bottom-0 min-[860px]:z-20 min-[860px]:mt-0 min-[860px]:w-[224px] lg:-right-2 lg:w-[238px]">
        <div className="phone-frame">
          <div className="phone-screen">
            <div className="phone-notch" aria-hidden="true" />
            <button
              type="button"
              onClick={() => setAndroidView(v => (v === 'player' ? 'discover' : 'player'))}
              className="group relative block w-full cursor-pointer text-left focus:outline-none"
              aria-label="点击切换 Android 播放页与发现页截图"
            >
              <img
                src={androidSrc}
                alt={androidView === 'player' ? 'glMusic Android 氛围播放页' : 'glMusic Android 发现页'}
                className="aspect-[9/20] w-full object-cover transition-opacity duration-300"
              />
              <span className="absolute right-2.5 bottom-2.5 left-2.5 flex items-center justify-between rounded-full border border-white/15 bg-black/75 px-3 py-1.5 text-[11px] font-medium text-[#F8F8FA] backdrop-blur-md">
                <span>{androidView === 'player' ? 'Android · 氛围播放' : 'Android · 发现页'}</span>
                <span className="text-[10px] text-[#9CA0AE] group-hover:text-white">
                  切换 ↻
                </span>
              </span>
            </button>
          </div>
        </div>
      </div>
    </div>
  )
}
