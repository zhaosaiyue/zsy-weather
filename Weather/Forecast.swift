import SwiftUI

extension Optional where Wrapped == String {
    func unit(_ suffix: String = "") -> String {
        guard let value = self, !value.isEmpty else { return "—" }
        return value + suffix
    }
}

struct SkyIcon: View {
    let text: String?
    var night = false

    var symbol: String {
        guard let text else { return "questionmark.circle" }
        if text.contains("雷") { return "cloud.bolt.rain.fill" }
        if text.contains("雪") { return "cloud.snow.fill" }
        if text.contains("暴雨") { return "cloud.heavyrain.fill" }
        if text.contains("雨") { return "cloud.rain.fill" }
        if text.contains("雾") || text.contains("霾") { return "cloud.fog.fill" }
        if text.contains("云") { return night ? "cloud.moon.fill" : "cloud.sun.fill" }
        if text.contains("晴") { return night ? "moon.stars.fill" : "sun.max.fill" }
        return "cloud.fill"
    }

    var body: some View {
        Image(systemName: symbol).symbolRenderingMode(.multicolor)
            .accessibilityLabel(text.unit())
    }
}

extension View {
    func panel(vertical: CGFloat = 18) -> some View {
        padding(.horizontal, 18).padding(.vertical, vertical).frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.18), lineWidth: 0.8) }
    }
}

struct Forecast: View {
    let data: Snapshot
    let date: Date
    @ScaledMetric(relativeTo: .caption) private var column: CGFloat = 60
    @ScaledMetric private var temperatureWidth: CGFloat = 48
    @ScaledMetric private var tile: CGFloat = 132

    var body: some View {
        VStack(spacing: 16) {
            if let window = data.precipitationWindow(at: date) {
                PrecipitationPanel(window: window)
            }
            hourly
            daily
            if let report = data[.air], let aqi = report.chinaAQI, let entry = data.entries[.air] {
                AirPanel(index: aqi, pollutants: report.pollutants ?? [], fetched: entry.fetched, stale: !data.fresh(.air, at: date))
            }
            if let light = data.daylight(date) {
                DaylightPanel(light: light, date: date)
            }
            if let now = data[.now]?.now {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: tile), spacing: 16)], spacing: 16) {
                    metric("体感", "thermometer.medium", now.feelsLike.unit("°"))
                    metric("湿度", "humidity", now.humidity.unit("%"))
                    metric("风向风力", "wind", now.windDir.unit() + " " + now.windScale.unit("级"))
                    metric("气压", "gauge.medium", now.pressure.unit(" hPa"))
                }
            }
        }
    }

    private func metric(_ title: String, _ icon: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }.panel()
    }

    private var hourly: some View {
        let hours = data.upcoming(at: date)
        return Group {
            if hours.isEmpty { Text("暂无逐小时数据").foregroundStyle(.secondary) }
            else { hourlyStrip(hours) }
        }.panel(vertical: 12)
    }

    private func hourlyStrip(_ hours: [Hour]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(spacing: 10) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(hours, id: \.fxTime) { hour in
                        if let time = LocalTime.parse(hour.fxTime) {
                            VStack(spacing: 10) {
                                Text(LocalTime.hourLabel(time, from: date))
                                    .font(.caption).foregroundStyle(.secondary)
                                SkyIcon(text: hour.text, night: data.isNight(time)).font(.title2)
                                Text(hour.temp.unit("°")).font(.headline)
                            }.frame(width: column)
                        }
                    }
                }
                trend(hours).frame(width: CGFloat(hours.count) * column, height: 40)
                if !hours.allSatisfy({ $0.pop == "0" }) {
                    HStack(spacing: 0) {
                        ForEach(hours, id: \.fxTime) { hour in
                            Text(hour.pop.unit("%")).font(.caption).foregroundStyle(.blue)
                                .frame(width: column)
                                .accessibilityLabel("降水概率" + hour.pop.unit("%"))
                        }
                    }
                }
            }
        }
    }

    // 曲线与小时共用列宽，缺失温度时断开，避免插补。
    private func trend(_ hours: [Hour]) -> some View {
        let values = hours.map { Double($0.temp ?? "") }
        let valid = values.compactMap { $0 }
        let low = valid.min() ?? 0
        let high = valid.max() ?? low
        // 小幅波动按至少 8℃ 的纵轴范围居中显示。
        let span = max(8, high - low)
        return Canvas { context, size in
            var line = Path()
            var dots = Path()
            var previous: CGPoint?
            for (index, value) in values.enumerated() {
                guard let value else { previous = nil; continue }
                let ratio = 0.5 + (value - (high + low) / 2) / span
                let point = CGPoint(x: column * (CGFloat(index) + 0.5), y: 35 - 30 * ratio)
                if let previous {
                    let mid = (point.x + previous.x) / 2
                    line.addCurve(to: point, control1: CGPoint(x: mid, y: previous.y),
                                  control2: CGPoint(x: mid, y: point.y))
                } else { line.move(to: point) }
                dots.addEllipse(in: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))
                previous = point
            }
            let ink = GraphicsContext.Shading.linearGradient(Gradient(colors: [.orange, .teal, .blue]),
                                                             startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
            context.stroke(line, with: ink, lineWidth: 2)
            context.fill(dots, with: ink)
        }.accessibilityHidden(true)
    }

    private func temperatureBar(_ day: Day, low: Double, span: Double, current: Double?) -> some View {
        GeometryReader { geo in
            if let minT = Double(day.tempMin ?? ""), let maxT = Double(day.tempMax ?? "") {
                let width = max(0, geo.size.width - 10)
                let start = 5 + width * (minT - low) / span
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(LinearGradient(colors: [.teal, .orange], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(3, width * (maxT - minT) / span))
                        .offset(x: start)
                    if let current {
                        Circle().fill(.white).overlay(Circle().stroke(.black.opacity(0.45), lineWidth: 1))
                            .frame(width: 10, height: 10)
                            .offset(x: width * (current - low) / span)
                    }
                }.frame(height: 6)
            }
        }.frame(maxWidth: 106).frame(height: 6).accessibilityHidden(true)
    }

    private var daily: some View {
        let days = (data[.days]?.daily ?? []).filter { ($0.fxDate ?? "") >= LocalTime.format(date) }
        let past = data.yesterday(at: date)
        let now = data[.now]?.now
        let observed = LocalTime.parse(now?.obsTime)
        let current = observed.flatMap { time -> Double? in
            guard data.fresh(.now, at: date), LocalTime.calendar.isDate(time, inSameDayAs: date) else { return nil }
            return Double(now?.temp ?? "")
        }
        let range = (days + [past].compactMap { $0 }).flatMap { [$0.tempMin, $0.tempMax] }.compactMap { Double($0 ?? "") } + [current].compactMap { $0 }
        let low = range.min() ?? 0
        let span = max(1, (range.max() ?? 0) - low)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(-1..<7, id: \.self) { i in
                let stamp = LocalTime.day(i, from: date)
                let day = i == -1 ? past : days.first { $0.fxDate == stamp }
                let title = i < 2 ? ["昨天", "今天", "明天"][i + 1] : LocalTime.format(LocalTime.parse(stamp)!, "EEE")
                if i != -1 { Divider() }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(title).fontWeight(i == 0 ? .bold : .regular)
                        Spacer()
                        if let day {
                            Text(day.tempMin.unit("°")).foregroundStyle(.secondary)
                                .frame(width: temperatureWidth, alignment: .trailing)
                            temperatureBar(day, low: low, span: span, current: i == 0 ? current : nil)
                            Text(day.tempMax.unit("°")).frame(width: temperatureWidth, alignment: .leading)
                        } else { Text("暂无数据").foregroundStyle(.secondary) }
                    }.monospacedDigit()
                    if let day {
                        HStack {
                            let conditions = day.conditions
                            if let first = conditions.first {
                                SkyIcon(text: first, night: day.textDay?.isEmpty != false)
                                Text(conditions.joined(separator: " 转 "))
                            } else { Text("—") }
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.panel(vertical: 12)
    }
}
