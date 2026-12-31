import SwiftUI

struct SkyBackground: View {
    let condition: String
    let date: Date
    let night: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    private var dark: Bool { scheme == .dark }
    private var hour: Int { LocalTime.calendar.component(.hour, from: date) }
    private var snow: Bool { condition.contains("雪") }
    private var rain: Bool { condition.contains("雨") && !snow }
    private var clear: Bool { condition.contains("晴") }

    private var tint: Color {
        if snow { return Color(red: 0.57, green: 0.76, blue: 0.88) }
        if rain { return Color(red: 0.24, green: 0.43, blue: 0.58) }
        if condition.contains("雾") || condition.contains("霾") { return .gray }
        if !clear { return Color(red: 0.39, green: 0.56, blue: 0.73) }
        if night { return .indigo }
        if (17...18).contains(hour) { return .orange }
        return Color(red: 0.12, green: 0.59, blue: 0.91)
    }

    var body: some View {
        ZStack {
            dark ? Color(red: 0.035, green: 0.065, blue: 0.11) : Color(red: 0.94, green: 0.97, blue: 1)
            LinearGradient(colors: [tint.opacity(dark ? 0.48 : 0.59), .clear],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [(clear && !night ? Color.yellow : .white)
                .opacity(dark ? 0.13 : 0.38), .clear], center: UnitPoint(x: 0.85, y: 0.13),
                           startRadius: 0, endRadius: 225)
            if rain || snow || (clear && night) {
                TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduceMotion || phase != .active || (!snow && !rain))) { tick in
                    particles(at: reduceMotion ? 0 : tick.date.timeIntervalSinceReferenceDate)
                }
            }
        }.ignoresSafeArea().accessibilityHidden(true).allowsHitTesting(false)
    }

    private func particles(at time: Double) -> some View {
        Canvas { context, size in
            let speed = rain ? 0.43 : (snow ? 0.065 : 0)
            for i in 0..<64 {
                let seed = Double(i)
                let x = (seed * 0.618).truncatingRemainder(dividingBy: 1) * size.width
                let y = (seed * 0.317 + time * speed * (1 + Double(i % 4) / 5))
                    .truncatingRemainder(dividingBy: 1) * size.height
                let radius: CGFloat = snow ? 3 : 1.6
                let rect = CGRect(x: x, y: y, width: rain ? 1 : radius, height: rain ? 13 : radius)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(rain ? 0.24 : 0.52)))
            }
        }
    }
}
