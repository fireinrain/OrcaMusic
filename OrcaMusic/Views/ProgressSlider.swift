import SwiftUI

struct ProgressSlider: View {
    @Binding var value: Double
    var trackHeight: Double
    var activeColor: Color?
    var inactiveColor: Color?
    var interactiveHeight: CGFloat = 8
    var commitsOnDragEnd: Bool = false
    var onCommit: ((Double) -> Void)?
    @State private var isHovering = false
    @State private var isDragging = false
    @State private var dragValue: Double = 0

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let displayedValue = isDragging && commitsOnDragEnd ? dragValue : value
            let trackH: CGFloat = (isHovering || isDragging) ? max(trackHeight + 1.5, 4.5) : trackHeight

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(inactiveColor ?? Color.primary.opacity(0.18))
                    .frame(height: trackH)

                Capsule()
                    .fill(activeColor ?? Color.primary.opacity(0.85))
                    .frame(width: width > 0 ? max(0, min(width, width * displayedValue)) : 0, height: trackH)
            }
            .frame(height: geo.size.height, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            dragValue = value
                        }
                        isDragging = true
                        if width > 0 {
                            let newValue = min(max(drag.location.x / width, 0), 1)
                            if commitsOnDragEnd {
                                dragValue = newValue
                            } else {
                                value = newValue
                            }
                        }
                    }
                    .onEnded { _ in
                        if commitsOnDragEnd {
                            value = dragValue
                            onCommit?(dragValue)
                        }
                        isDragging = false
                    }
            )
            .onHover { isHovered in withAnimation(.easeInOut(duration: 0.15)) { isHovering = isHovered } }
        }
        .frame(height: interactiveHeight)
    }
}
