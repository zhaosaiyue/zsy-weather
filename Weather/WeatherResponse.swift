import Foundation

// 和风天气 v1 的温度和气压带单位，湿度与降水概率使用 0 到 1 的比例。
struct WeatherResponse: Decodable {
    struct Value: Decodable { let value: Double? }
    struct Condition: Decodable { let text: String? }
    struct Rain: Decodable { let probability: Double? }
    struct Wind: Decodable {
        struct Direction: Decodable { let compass: String? }
        let direction: Direction?
        let scale: Int?

        var name: String? {
            let directions = [
                "n":"北", "nne":"北东北", "ne":"东北", "ene":"东东北",
                "e":"东", "ese":"东东南", "se":"东南", "sse":"南东南",
                "s":"南", "ssw":"南西南", "sw":"西南", "wsw":"西西南",
                "w":"西", "wnw":"西西北", "nw":"西北", "nnw":"北西北"
            ]
            guard let code = direction?.compass?.lowercased(), let point = directions[code] else { return nil }
            return point + "风"
        }
    }

    struct Hourly: Decodable {
        let forecastTime: String
        let condition: Condition?
        let temperature: Value?
        let precipitation: Rain?
    }

    struct Daily: Decodable {
        struct Period: Decodable { let condition: Condition? }
        let forecastStartTime: String
        let astro: Daylight?
        let temperatureMin, temperatureMax: Value?
        let daytime, nighttime: Period?
    }

    let validTime: String?
    let temperature, feelsLike, pressure: Value?
    let humidity: Double?
    let condition: Condition?
    let wind: Wind?
    let hours: [Hourly]?
    let days: [Daily]?
    let metadata: Report.Metadata?

    private func number(_ value: Double?, multiplier: Double = 1) -> String? {
        value.map { String(Int(($0 * multiplier).rounded())) }
    }

    var report: Report {
        let current = validTime.map {
            Current(obsTime: $0, temp: number(temperature?.value), feelsLike: number(feelsLike?.value),
                    text: condition?.text, humidity: number(humidity, multiplier: 100), windDir: wind?.name,
                    windScale: wind?.scale.map(String.init), pressure: number(pressure?.value))
        }
        let hourly = hours?.map {
            Hour(fxTime: $0.forecastTime, temp: number($0.temperature?.value), text: $0.condition?.text,
                 pop: number($0.precipitation?.probability, multiplier: 100))
        }
        let daily = days?.compactMap { day -> Day? in
            guard let start = LocalTime.parse(day.forecastStartTime) else { return nil }
            return Day(fxDate: LocalTime.format(start), tempMin: number(day.temperatureMin?.value),
                tempMax: number(day.temperatureMax?.value), textDay: day.daytime?.condition?.text,
                textNight: day.nighttime?.condition?.text, astro: day.astro)
        }
        return Report(now: current, hourly: hourly, daily: daily, metadata: metadata)
    }
}
