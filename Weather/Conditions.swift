import Foundation

struct Daylight: Codable {
    let sunrise, sunset: String?
}

struct SunTimes {
    let rise, set: Date
    var minutes: Int { Int(set.timeIntervalSince(rise) / 60) }
}

struct AirIndex: Codable {
    struct Primary: Codable { let name: String? }
    let code: String
    let aqiDisplay, category, level: String?
    let primaryPollutant: Primary?
}

struct Pollutant: Codable {
    struct Concentration: Codable {
        let value: Double
        let unit: String
    }
    let code: String
    let concentration: Concentration?
}

struct MinuteForecast: Codable {
    let fxTime, precip: String
    let type: String?
}

struct PrecipitationWindow {
    static let interval: TimeInterval = 5 * 60
    struct Sample {
        let time: Date
        let amount: Double
        let type: String?
    }
    let samples: [Sample]
    let summary: String
    let snow: Bool
}

extension Snapshot {
    func daylight(_ date: Date) -> SunTimes? {
        let stamp = LocalTime.format(date)
        guard let astro = self[.days]?.daily?.first(where: { $0.fxDate == stamp })?.astro,
              let rise = LocalTime.parse(astro.sunrise), let set = LocalTime.parse(astro.sunset),
              rise < set else { return nil }
        return SunTimes(rise: rise, set: set)
    }

    func isNight(_ date: Date) -> Bool {
        guard let sun = daylight(date) else { return LocalTime.isNight(date) }
        return date < sun.rise || date >= sun.set
    }

    func precipitationWindow(at date: Date) -> PrecipitationWindow? {
        guard fresh(.minutes, at: date), let forecast = self[.minutes]?.minutely else { return nil }
        let interval = PrecipitationWindow.interval
        let samples = forecast.compactMap { item -> PrecipitationWindow.Sample? in
            guard let time = LocalTime.parse(item.fxTime), time.addingTimeInterval(interval) > date,
                  time < date.addingTimeInterval(2 * 3600), let amount = Double(item.precip),
                  amount.isFinite, amount >= 0 else { return nil }
            return .init(time: time, amount: amount, type: item.type)
        }.sorted { $0.time < $1.time }
        // 零降水时也可能带有雨雪类型，只看正值。缺报或预报结束都不能推断停雨。
        guard let first = samples.firstIndex(where: { $0.amount > 0 }) else { return nil }
        let start = samples[first]
        let snow = start.type == "snow"
        let kind = snow ? "降雪" : (start.type == "rain" ? "降雨" : "降水")
        func clock(_ time: Date) -> String {
            let prefix = LocalTime.calendar.isDate(time, inSameDayAs: date) ? "" : "明天 "
            return prefix + LocalTime.format(time, "HH:mm")
        }
        var summary = start.time <= date ? "当前时段预计有" + kind : "预计 " + clock(start.time) + " 开始" + kind
        var last = start.time
        for next in samples.dropFirst(first + 1) {
            guard next.time.timeIntervalSince(last) == interval else { break }
            if next.amount == 0 {
                summary += "，约 " + clock(next.time) + " 停止"
                break
            }
            last = next.time
        }
        return PrecipitationWindow(samples: samples, summary: summary, snow: snow)
    }
}
