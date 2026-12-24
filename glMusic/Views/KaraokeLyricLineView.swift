import SwiftUI

/// 逐字卡拉OK动效歌词单行组件（单层硬件裁剪，支持全屏与桌面歌词复用）
struct KaraokeLyricLineView: View {

    let text: String
    let isActive: Bool
    let progress: Double
    let font: Font
    let textAlignment: TextAlignment
    var inactiveColor: Color = Color.white.opacity(0.35)
    var customGradient: [Color]?
    /// 逐字数据（有则按词排版扫光，换行时按阅读顺序逐行亮；无则整块遮罩）
    var words: [LyricWord] = []
    var currentTime: TimeInterval = 0
    /// 是否允许换行（桌面歌词单行截断，传 false 保持整块遮罩）
    var wraps: Bool = true

    private var activeGradient: LinearGradient {
        if let custom = customGradient, !custom.isEmpty {
            return LinearGradient(colors: custom, startPoint: .top, endPoint: .bottom)
        }
        // 高光纯白，不用主题渐变（颜色太多看着乱）
        return LinearGradient(colors: [.white, .white], startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        if isActive && wraps && !words.isEmpty && progress > 0.0 && progress < 1.0 {
            // 按词流式排版：每个词只按自己的时间扫光，
            // 换行后第二行等唱到才亮（整块矩形遮罩会上下两行同时亮）
            WordFlowLayout(alignment: textAlignment) {
                ForEach(words) { word in
                    wordView(word)
                        .layoutValue(key: TrailingSpaceKey.self, value: word.text.hasSuffix(" ") || word.text.hasSuffix("\u{3000}"))
                }
            }
            // 定死可用宽度，否则布局按不限宽算高度（一行），
            // 实际换成两行时会压到下面的翻译上
            .frame(maxWidth: .infinity, alignment: textAlignment == .center ? .center : (textAlignment == .trailing ? .trailing : .leading))
        } else if isActive && progress > 0.0 && progress < 1.0 {
            let safeProgress = min(1.0, max(0.0, progress))
            ZStack(alignment: .leading) {
                Text(text)
                    .font(font)
                    .multilineTextAlignment(textAlignment)
                    .foregroundStyle(inactiveColor)

                Text(text)
                    .font(font)
                    .multilineTextAlignment(textAlignment)
                    .foregroundStyle(activeGradient)
                    .mask(alignment: .leading) {
                        GeometryReader { geo in
                            Rectangle()
                                .frame(width: max(0, geo.size.width * safeProgress))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        }
                    }
            }
        } else if isActive && progress >= 1.0 {
            Text(text)
                .font(font)
                .multilineTextAlignment(textAlignment)
                .foregroundStyle(activeGradient)
        } else {
            Text(text)
                .font(font)
                .multilineTextAlignment(textAlignment)
                .foregroundStyle(inactiveColor)
        }
    }

    @ViewBuilder
    private func wordView(_ word: LyricWord) -> some View {
        let core = word.text.trimmingCharacters(in: .whitespaces)
        if core.isEmpty {
            // 纯空格词：占一个词距宽度
            Color.clear.frame(width: 8, height: 1)
        } else {
            let frac: Double = {
                if currentTime <= word.time { return 0 }
                if currentTime >= word.time + word.duration { return 1 }
                return (currentTime - word.time) / max(0.01, word.duration)
            }()
            // 只有正在唱的词才叠两层+遮罩；已唱完/未唱到只画一层，
            // 避免整行每词双层在 30Hz 下拖慢滚动动画
            if frac <= 0 {
                Text(core)
                    .font(font)
                    .foregroundStyle(inactiveColor)
                    .fixedSize()
            } else if frac >= 1 {
                Text(core)
                    .font(font)
                    .foregroundStyle(activeGradient)
                    .fixedSize()
            } else {
                ZStack(alignment: .leading) {
                    Text(core)
                        .font(font)
                        .foregroundStyle(inactiveColor)
                    Text(core)
                        .font(font)
                        .foregroundStyle(activeGradient)
                        .mask(alignment: .leading) {
                            GeometryReader { geo in
                                Rectangle()
                                    .frame(width: max(0, geo.size.width * frac))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            }
                        }
                }
                .fixedSize()
            }
        }
    }
}

private struct TrailingSpaceKey: LayoutValueKey {
    static let defaultValue = false
}

/// 逐字歌词流式排版：按词顺序排满一行再换行，行内按对齐方式偏移
private struct WordFlowLayout: Layout {
    let alignment: TextAlignment

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> [CGSize] {
        subviews.map { $0.sizeThatFits(.unspecified) }
    }

    private func rows(subviews: Subviews, sizes: [CGSize], maxWidth: CGFloat) -> [Row] {
        var result: [Row] = []
        var row = Row()
        var prevSpace: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = sizes[index]
            let gap = row.indices.isEmpty ? 0 : prevSpace
            if !row.indices.isEmpty && row.width + gap + size.width > maxWidth {
                result.append(row)
                row = Row()
            }
            row.width += (row.indices.isEmpty ? 0 : prevSpace) + size.width
            row.indices.append(index)
            row.height = max(row.height, size.height)
            prevSpace = subview[TrailingSpaceKey.self] ? size.height * 0.24 : 0
        }
        if !row.indices.isEmpty { result.append(row) }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) -> CGSize {
        if cache.count != subviews.count { cache = makeCache(subviews: subviews) }
        let maxWidth = proposal.width ?? .infinity
        let rows = rows(subviews: subviews, sizes: cache, maxWidth: maxWidth)
        let width = min(maxWidth, rows.map(\.width).max() ?? 0)
        let height = rows.map(\.height).reduce(0, +)
        return CGSize(width: width == .infinity ? (rows.map(\.width).max() ?? 0) : width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) {
        if cache.count != subviews.count { cache = makeCache(subviews: subviews) }
        let rows = rows(subviews: subviews, sizes: cache, maxWidth: bounds.width)
        var y = bounds.minY
        for row in rows {
            var x: CGFloat
            switch alignment {
            case .center: x = bounds.minX + (bounds.width - row.width) / 2
            case .trailing: x = bounds.maxX - row.width
            default: x = bounds.minX
            }
            for (position, index) in row.indices.enumerated() {
                let subview = subviews[index]
                let size = cache[index]
                if position > 0 {
                    let prevIndex = row.indices[position - 1]
                    if subviews[prevIndex][TrailingSpaceKey.self] {
                        x += cache[prevIndex].height * 0.24
                    }
                }
                subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width
            }
            y += row.height
        }
    }
}
