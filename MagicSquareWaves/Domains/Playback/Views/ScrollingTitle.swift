import SwiftUI

struct ScrollingTitle: View {
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var start = Date()
    @ScaledMetric(relativeTo: .title) private var height: CGFloat = 36

    var body: some View {
        GeometryReader { geometry in
            if reduceMotion {
                Text(title)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                let scrolls = textWidth > geometry.size.width
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !scrolls)) { timeline in
                    let gap: CGFloat = 32
                    let distance = textWidth + gap
                    let traveled = CGFloat(max(0, timeline.date.timeIntervalSince(start))) * 35
                    let offset = scrolls ? traveled.truncatingRemainder(dividingBy: distance) : 0
                    HStack(spacing: gap) {
                        Text(title)
                            .fixedSize()
                            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
                                textWidth = width
                                start = Date()
                            }
                        if scrolls {
                            Text(title).fixedSize()
                        }
                    }
                    .offset(x: -offset)
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
                }
            }
        }
        .font(AppFont.playerTitle)
        .frame(height: height)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}
