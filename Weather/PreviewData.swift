#if DEBUG
import SwiftUI

private enum PreviewWeather {
    case sunny, storm, offline, empty

    @MainActor
    func home() -> some View {
        let message = self == .offline ? "网络异常 · 当前展示缓存" : nil
        return Home(preview: WeatherModel(preview: snapshot(at: Date()), message: message)).disabled(true)
    }

    func snapshot(at date: Date) -> Snapshot {
        if self == .empty { return Snapshot() }
        var snapshot = Snapshot()
        let fetched = self == .offline ? date.addingTimeInterval(-1800) : date
        let storm = self == .storm
        let minTemps = [15, 16, 13, 12, 14, 13, 16]
        let maxTemps = [26, 27, 20, 21, 24, 25, 27]
        let skies = [storm ? "暴雨" : "晴", "多云", "小雨", "阴", "多云", "晴", "晴"]
        let stamp = "yyyy-MM-dd'T'HH:mmXXXXX"
        func add(_ kind: SectionKind, _ report: Report) {
            snapshot.entries[kind] = .init(fetched: fetched, report: report)
        }
        let current = Current(obsTime: LocalTime.format(fetched, stamp), temp: storm ? "18" : "24",
                              feelsLike: storm ? "17" : "25", text: skies[0], humidity: storm ? "92" : "48",
                              windDir: "东南风", windScale: "3", pressure: "1012")
        let days = (0..<7).map { i in
            Day(fxDate: LocalTime.day(i, from: date), tempMin: String(minTemps[i]),
                tempMax: String(maxTemps[i]), textDay: skies[i], textNight: i == 2 ? "阴" : skies[i],
                astro: Daylight(sunrise: LocalTime.day(i, from: date) + " 06:20",
                                sunset: LocalTime.day(i, from: date) + " 18:40"))
        }
        let past = Day(fxDate: LocalTime.day(-1, from: date), tempMin: "14", tempMax: "25", textDay: "晴", textNight: "晴")
        add(.days, Report(daily: [past] + days))
        snapshot.rollForecasts(at: date)
        let index = AirIndex(code: "cn-mee", aqiDisplay: "36", category: "优", level: "1", primaryPollutant: nil)
        add(.air, Report(indexes: [index], pollutants: [
            Pollutant(code: "pm2p5", concentration: .init(value: 12, unit: "μg/m³")),
            Pollutant(code: "pm10", concentration: .init(value: 22, unit: "μg/m³"))
        ]))
        let samples = (0..<24).map { i in
            let time = fetched.addingTimeInterval(Double(i) * PrecipitationWindow.interval)
            let amount = storm ? max(0, 8 - abs(i - 8)) : 0
            return MinuteForecast(fxTime: LocalTime.format(time, stamp), precip: String(amount), type: "rain")
        }
        add(.minutes, Report(minutely: samples))
        var hours = [Hour]()
        let start = LocalTime.calendar.dateInterval(of: .hour, for: date)!.start
        for i in 1...24 {
            let time = start.addingTimeInterval(Double(i) * 3600)
            let temp = Int(21 + 5 * cos(Double(i - 3) * .pi / 12))
            hours.append(Hour(fxTime: LocalTime.format(time, stamp), temp: String(storm ? temp - 5 : temp),
                              text: i < 5 ? skies[0] : "多云", pop: storm ? "85" : "10"))
        }
        add(.hours, Report(hourly: hours))
        add(.now, Report(now: current))
        let warning = Warning(id: "sample", headline: "暴雨橙色预警（预览）", severity: "severe",
                              senderName: "示例气象台", issuedTime: current.obsTime, effectiveTime: current.obsTime,
                              expireTime: LocalTime.format(date.addingTimeInterval(10800), stamp),
                              description: "未来三小时局地有强降水。", instruction: "避免前往低洼积水路段。")
        add(.alerts, Report(alerts: storm ? [warning] : []))
        return snapshot
    }
}

#Preview("晴天") { PreviewWeather.sunny.home().preferredColorScheme(.light) }
#Preview("暴雨预警") { PreviewWeather.storm.home().preferredColorScheme(.dark) }
#Preview("断网缓存") { PreviewWeather.offline.home().dynamicTypeSize(.accessibility1) }
#Preview("空数据") { PreviewWeather.empty.home() }
#endif
