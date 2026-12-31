import SwiftUI

struct PrecipitationPanel: View {
    let window: PrecipitationWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(window.summary, systemImage: window.snow ? "snowflake" : "cloud.rain.fill")
                .font(.subheadline.weight(.medium))
            if let first = window.samples.first, let last = window.samples.last {
                let duration = last.time.timeIntervalSince(first.time) + PrecipitationWindow.interval
                let peak = window.samples.map(\.amount).max() ?? 1
                Canvas { context, size in
                    let width = size.width * PrecipitationWindow.interval / duration
                    for sample in window.samples {
                        let x = size.width * sample.time.timeIntervalSince(first.time) / duration
                        let h = max(2, size.height * sample.amount / peak)
                        let rect = CGRect(x: x, y: size.height - h, width: max(1, width - 2), height: h)
                        let color: Color = sample.amount == 0 ? .secondary.opacity(0.35) : .blue
                        context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
                    }
                }.frame(height: 34).accessibilityHidden(true)
                HStack {
                    Text(LocalTime.format(first.time, "HH:mm"))
                    Spacer()
                    Text("降水强度")
                    Spacer()
                    Text(LocalTime.format(last.time.addingTimeInterval(PrecipitationWindow.interval), "HH:mm"))
                }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }.panel(vertical: 14)
    }
}

struct AirPanel: View {
    let index: AirIndex
    let pollutants: [Pollutant]
    let fetched: Date
    let stale: Bool

    private var color: Color {
        switch index.level {
        case "1": return .green
        case "2": return .yellow
        case "3": return .orange
        case "4": return .red
        case "5": return .purple
        case "6": return Color(red: 0.5, green: 0, blue: 0.14)
        default: return .secondary
        }
    }

    var body: some View {
        DisclosureGroup {
            VStack(spacing: 8) {
                ForEach(["pm2p5", "pm10"], id: \.self) { code in
                    if let item = pollutants.first(where: { $0.code == code })?.concentration {
                        LabeledContent(code == "pm10" ? "PM10" : "PM2.5",
                                       value: item.value.formatted() + " " + item.unit)
                    }
                }
                if let primary = index.primaryPollutant?.name, !primary.isEmpty {
                    LabeledContent("首要污染物", value: primary)
                }
                LabeledContent("获取时间", value: LocalTime.format(fetched, "M月d日 HH:mm"))
            }.font(.subheadline).padding(.top, 8)
        } label: {
            HStack {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(stale ? "空气质量 · 缓存" : "空气质量").fontWeight(.medium)
                Spacer()
                Text("AQI " + index.aqiDisplay.unit() + " · " + index.category.unit()).monospacedDigit()
            }.foregroundStyle(.primary)
        }.panel(vertical: 14)
    }
}

struct DaylightPanel: View {
    let light: SunTimes
    let date: Date
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        VStack(spacing: 10) {
            layout {
                Label("日出 " + LocalTime.format(light.rise, "HH:mm"), systemImage: "sunrise.fill")
                if !size.isAccessibilitySize { Spacer() }
                Label("日落 " + LocalTime.format(light.set, "HH:mm"), systemImage: "sunset.fill")
            }.symbolRenderingMode(.multicolor).font(.subheadline.weight(.medium)).monospacedDigit()
            let progress = date.timeIntervalSince(light.rise) / light.set.timeIntervalSince(light.rise)
            ProgressView(value: min(1, max(0, progress))).tint(.orange).accessibilityLabel("白昼进度")
            Text("白昼 \(light.minutes / 60)小时\(light.minutes % 60)分").font(.caption).foregroundStyle(.secondary)
        }.panel(vertical: 14)
    }
}
