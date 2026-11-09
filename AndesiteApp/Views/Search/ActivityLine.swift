import SwiftUI

/// A quiet loading indicator: a short soft-edged glow gliding along a
/// hairline. Appears only after a brief delay, so fast searches don't
/// flicker, and fades out when done.
struct ActivityLine: View {
    let isActive: Bool
    @State private var isVisible = false

    var body: some View {
        TimelineView(.animation(paused: !isVisible)) { context in
            GeometryReader { geometry in
                let width = geometry.size.width
                let glow = max(width * 0.35, 40)
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                let eased = 0.5 - cos(phase * .pi) / 2
                // The accent chosen in Settings, faded at both ends.
                Rectangle().fill(.tint)
                    .mask(LinearGradient(colors: [.clear, .black, .clear], startPoint: .leading, endPoint: .trailing))
                    .frame(width: glow)
                    .offset(x: -glow + (width + glow) * eased)
            }
        }
        .frame(height: 2)
        .opacity(isVisible ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: isVisible)
        .task(id: isActive) {
            if isActive {
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled { isVisible = true }
            } else {
                isVisible = false
            }
        }
        .accessibilityHidden(true)
    }
}
