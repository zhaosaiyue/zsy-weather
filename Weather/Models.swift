import Foundation

enum LocalTime {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    // 每个格式器只配置一次，避免时间轴刷新时逐行重复解析格式。
    private static let formatters = NSCache<NSString, DateFormatter>()

    private static func formatter(_ pattern: String) -> DateFormatter {
        if let cached = formatters.object(forKey: pattern as NSString) { return cached }
        let value = DateFormatter()
        value.locale = Locale(identifier: "zh_CN")
        value.calendar = calendar
        value.timeZone = calendar.timeZone
        value.dateFormat = pattern
        formatters.setObject(value, forKey: pattern as NSString)
        return value
    }

    static func format(_ date: Date, _ pattern: String = "yyyy-MM-dd") -> String {
        formatter(pattern).string(from: date)
    }

    static func parse(_ value: String?) -> Date? {
        guard let value else { return nil }
        for pattern in ["yyyy-MM-dd'T'HH:mmXXXXX", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", "yyyy-MM-dd"] {
            if let date = formatter(pattern).date(from: value) { return date }
        }
        return nil
    }

    static func hourLabel(_ time: Date, from date: Date) -> String {
        let nextMidnight = calendar.component(.hour, from: time) == 0 && !calendar.isDate(time, inSameDayAs: date)
        return (nextMidnight ? "明天 " : "") + format(time, "HH时")
    }

    static func warningTime(_ value: String?) -> String {
        guard let date = parse(value) else { return "—" }
        return format(date, "yyyy年M月d日 HH:mm")
    }

    static func day(_ offset: Int, from date: Date) -> String {
        format(calendar.date(byAdding: .day, value: offset, to: date)!)
    }
}

struct Place: Decodable, Identifiable {
    let id, name, adm1, adm2, lat, lon: String
    var label: String {
        [adm1, adm2, name].reduce(into: [String]()) { parts, value in
            if !value.isEmpty && !parts.contains(value) { parts.append(value) }
        }.joined(separator: " · ")
    }
}

// 只保存用户搜索词、选择的显示名称和本地缓存键，不落盘 GeoAPI 响应。
struct Favorite: Codable, Identifiable {
    var id = UUID()
    let query, label: String
    let located: Bool
}

struct Current: Codable {
    let obsTime: String
    let temp, feelsLike, text, humidity, windDir, windScale, pressure: String?
}

struct Hour: Codable {
    var fxTime: String?
    let temp: String?
    var text, pop: String?
}

struct Day: Codable {
    var fxDate: String?
    let tempMin, tempMax: String?
    var textDay, textNight: String?
    var astro: Daylight?

    var conditions: [String] {
        let values = [textDay, textNight].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return values.count == 2 && values[0] == values[1] ? [values[0]] : values
    }
}

struct Warning: Codable, Identifiable {
    let id: String
    let headline, severity, senderName, issuedTime, effectiveTime, expireTime, description, instruction: String?
    struct Message: Codable { let code: String }
    var messageType: Message?

    enum Signal: String, CaseIterable {
        case red = "红色", orange = "橙色", yellow = "黄色", blue = "蓝色"
    }

    var signal: Signal? {
        Signal.allCases.first { headline?.contains($0.rawValue + "预警") == true }
    }

    var title: String {
        let name = headline.flatMap { $0.isEmpty ? nil : $0 } ?? "气象预警"
        return signal == nil ? name + " · " + level : name
    }

    // 按去除空白后的完整指南比对正文末尾，内容不一致时保留两份原文。
    var content: (body: String, guidance: [String]) {
        let spaces = CharacterSet.whitespacesAndNewlines
        var body = (description ?? "").trimmingCharacters(in: spaces)
        var guides = [String]()
        if let marker = body.range(of: #"防御指南\s*[：:]"#, options: .regularExpression) {
            let embedded = String(body[marker.upperBound...]).trimmingCharacters(in: spaces)
            if !embedded.isEmpty {
                guides.append(embedded)
                body = String(body[..<marker.lowerBound]).trimmingCharacters(in: spaces)
            }
        }
        let action = (instruction ?? "")
            .replacingOccurrences(of: #"^\s*防御指南\s*[：:]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: spaces)
        let normalized = action.filter { !$0.isWhitespace }
        if !action.isEmpty && !([body] + guides).contains(where: { $0.filter { !$0.isWhitespace }.hasSuffix(normalized) }) {
            guides.append(action)
        }
        // 保留原编号，仅在条目边界分段，避免拆开小数。
        let paragraphs = guides.flatMap { guide in
            guide.replacingOccurrences(of: #"(?<=[。；;！])\s*(?=\d+[、.．](?!\d))"#,
                                       with: "\n", options: .regularExpression)
                .split(whereSeparator: { $0.isNewline }).map { String($0) }
        }
        return (body, paragraphs)
    }

    private var level: String {
        switch severity?.lowercased() {
        case "extreme": return "极端"
        case "severe": return "严重"
        case "moderate": return "中等"
        case "minor": return "轻微"
        default: return "等级未定"
        }
    }

    func active(at now: Date, fetched: Date) -> Bool {
        guard messageType?.code != "cancel" else { return false }
        if let start = LocalTime.parse(effectiveTime), start > now { return false }
        if let end = LocalTime.parse(expireTime) { return end > now }
        return now.timeIntervalSince(fetched) < 180
    }
}

enum SectionKind: String, Codable, CaseIterable {
    case now = "实况", hours = "逐小时", days = "逐日", alerts = "预警", minutes = "分钟降水", air = "空气质量"
    var lifetime: TimeInterval {
        switch self {
        case .now: return 600
        case .hours, .days: return 3600
        case .alerts: return 180
        case .minutes: return 300
        case .air: return 1800
        }
    }
}

struct Report: Codable {
    struct Metadata: Codable { var attributions: [String]? }
    struct Reference: Codable { var sources, license: [String]? }
    var code: String?
    var now: Current?
    var hourly: [Hour]?
    var daily: [Day]?
    var alerts: [Warning]?
    var minutely: [MinuteForecast]?
    var indexes: [AirIndex]?
    var pollutants: [Pollutant]?

    var chinaAQI: AirIndex? { indexes?.first { $0.code == "cn-mee" } }
    var metadata: Metadata?
    var refer: Reference?

    func usable(_ kind: SectionKind) -> Bool {
        switch kind {
        case .now: return LocalTime.parse(now?.obsTime) != nil
        case .hours: return hourly?.isEmpty == false
        case .days: return daily?.isEmpty == false
        case .alerts: return alerts != nil
        case .minutes: return minutely?.contains { Double($0.precip) != nil && LocalTime.parse($0.fxTime) != nil } == true
        case .air: return chinaAQI != nil
        }
    }
}

struct Snapshot: Codable {
    struct Entry: Codable {
        let fetched: Date
        let report: Report
    }
    var entries: [SectionKind: Entry] = [:]
    subscript(_ kind: SectionKind) -> Report? { entries[kind]?.report }

    func fresh(_ kind: SectionKind, at date: Date) -> Bool {
        guard let entry = entries[kind] else { return false }
        let age = date.timeIntervalSince(entry.fetched)
        return age >= 0 && age < kind.lifetime && LocalTime.calendar.isDate(entry.fetched, inSameDayAs: date)
    }

    private(set) var previousForecast: Day?

    // 在覆盖逐日预报前移出昨天的数据，按北京时间跨日，旧版缓存也能直接沿用。
    mutating func rollForecasts(at date: Date) {
        let yesterday = LocalTime.day(-1, from: date)
        if previousForecast?.fxDate != yesterday {
            previousForecast = self[.days]?.daily?.first { $0.fxDate == yesterday }
        }
        guard let entry = entries[.days], let days = entry.report.daily else { return }
        var report = entry.report
        report.daily = (0..<7).compactMap { offset in
            let stamp = LocalTime.day(offset, from: date)
            return days.first { $0.fxDate == stamp }
        }
        entries[.days] = report.daily?.isEmpty == true ? nil : Entry(fetched: entry.fetched, report: report)
    }

    func yesterday(at date: Date) -> Day? {
        let stamp = LocalTime.day(-1, from: date)
        if previousForecast?.fxDate == stamp { return previousForecast }
        return self[.days]?.daily?.first { $0.fxDate == stamp }
    }

    var credits: [String] {
        var items = Set<String>()
        for entry in entries.values {
            let data = entry.report
            items.formUnion(data.refer?.sources ?? [])
            items.formUnion(data.refer?.license ?? [])
            items.formUnion(data.metadata?.attributions ?? [])
        }
        return items.sorted()
    }
}

extension LocalTime {
    static func isNight(_ date: Date) -> Bool {
        !(6..<19).contains(calendar.component(.hour, from: date))
    }
}

extension Snapshot {
    func upcoming(at date: Date) -> [Hour] {
        Array((self[.hours]?.hourly ?? []).filter {
            (LocalTime.parse($0.fxTime) ?? .distantPast) >= date
        }.prefix(24))
    }

    // 有效预警由首页置顶展示，摘要不重复占位。
    func outlook(at date: Date) -> (text: String, icon: String)? {
        guard activeWarnings(date).isEmpty else { return nil }
        let hasWindow = precipitationWindow(at: date) != nil
        if !hasWindow, let rain = precipitation(at: date) { return rain }
        if fresh(.now, at: date), let now = self[.now]?.now {
            let feels = Int(now.feelsLike ?? "")
            let windy = (Int(now.windScale ?? "") ?? 0) >= 6
            let wind = windy ? (now.windDir ?? "风力") + " " + (now.windScale ?? "") + " 级" : ""
            if windy, let feels, feels <= 0 {
                return (wind + "，体感 " + String(feels) + "℃，注意防风保暖", "wind")
            }
            if let feels, feels <= -10 || feels >= 35 {
                let tip = feels < 0 ? "注意保暖" : "注意防暑"
                return ((windy ? wind + "，" : "") + "体感 " + String(feels) + "℃，" + tip, "thermometer.medium")
            }
            if windy { return (wind + "，出门注意防风", "wind") }
        }
        guard !hasWindow else { return nil }
        if fresh(.days, at: date),
           let day = self[.days]?.daily?.first(where: { $0.fxDate == LocalTime.format(date) }),
           let high = Int(day.tempMax ?? ""), let low = Int(day.tempMin ?? "") {
            // 比较预报极值，分别描述高低温，避免把早晚变化混为同一趋势。
            if let past = yesterday(at: date) {
                let threshold = 5
                func change(_ name: String, _ current: Int, _ previous: String?) -> String? {
                    guard let old = Int(previous ?? ""), abs(current - old) >= threshold else { return nil }
                    return name + (current > old ? "升高" : "降低") + String(abs(current - old)) + "℃"
                }
                let changes = [change("最高温", high, past.tempMax), change("最低温", low, past.tempMin)].compactMap { $0 }
                if !changes.isEmpty { return ("比昨天，" + changes.joined(separator: "，"), "thermometer.medium") }
            }
            guard high - low >= 10 else { return nil }
            return ("今天预报温差 " + String(high - low) + "℃，早晚注意添衣", "sun.horizon")
        }
        return nil
    }

    private func precipitation(at date: Date) -> (text: String, icon: String)? {
        guard fresh(.hours, at: date) else { return nil }
        let end = date.addingTimeInterval(6 * 3600)
        for hour in upcoming(at: date) {
            guard let time = LocalTime.parse(hour.fxTime), time <= end else { continue }
            let stamp = (LocalTime.calendar.isDate(time, inSameDayAs: date) ? "" : "明天") + LocalTime.format(time, "HH:mm")
            let sky = hour.text ?? ""
            let pop = Int(hour.pop ?? "").flatMap { (0...100).contains($0) ? $0 : nil }
            let probability = pop.map { "降水概率 " + String($0) + "%" }
            if sky.contains("雨") || sky.contains("雪") {
                let detail = probability.map { "，" + $0 } ?? ""
                return (stamp + " 预计" + sky + detail, sky.contains("雪") ? "snowflake" : "cloud.rain")
            }
            guard let pop, let probability else { continue }
            if pop >= 50 { return (stamp + " " + probability, "drop.fill") }
        }
        return nil
    }
}

extension Snapshot {
    func activeWarnings(_ date: Date) -> [Warning] {
        guard let entry = entries[.alerts] else { return [] }
        return (entry.report.alerts ?? []).filter { $0.active(at: date, fetched: entry.fetched) }
    }
}
