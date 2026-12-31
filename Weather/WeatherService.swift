import Foundation

enum WeatherError: LocalizedError {
    case config, auth, limited, network, empty, invalid
    var errorDescription: String? {
        switch self {
        case .config: return "请配置 Secrets.xcconfig 中的和风天气域名和密钥"
        case .auth: return "请检查和风天气密钥、域名及接口权限"
        case .limited: return "请求受限，请检查额度或稍后再试"
        case .network: return "网络异常，请检查连接后重试"
        case .empty: return "暂无数据"
        case .invalid: return "天气服务返回异常"
        }
    }
}

struct QWeatherClient {
    private let host = Bundle.main.object(forInfoDictionaryKey: "QWeatherHost") as? String ?? ""
    private let key = Bundle.main.object(forInfoDictionaryKey: "QWeatherKey") as? String ?? ""
    var configured: Bool { !host.isEmpty && !key.isEmpty && !host.contains("/") }

    private func validate(_ code: Int) throws {
        switch code {
        case 200: break
        case 401, 403: throw WeatherError.auth
        case 402, 429: throw WeatherError.limited
        case 204, 404: throw WeatherError.empty
        default: throw WeatherError.invalid
        }
    }

    private func fetch<T: Decodable>(_ path: String, _ params: [String: String]) async throws -> T {
        var url = URLComponents()
        url.scheme = "https"
        url.host = host
        url.path = path
        url.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard configured, let endpoint = url.url else { throw WeatherError.config }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue(key, forHTTPHeaderField: "X-QW-Api-Key")
        let (data, response) = try await Self.session.data(for: request)
        try validate((response as? HTTPURLResponse)?.statusCode ?? 0)
        let decoder = JSONDecoder()
        if let status = try? decoder.decode(Status.self, from: data) {
            try validate(Int(status.code) ?? 0)
        }
        return try decoder.decode(T.self, from: data)
    }

    private static let session = URLSession(configuration: .ephemeral)
    private struct Status: Decodable { let code: String }
    private struct Search: Decodable { let location: [Place] }

    func search(_ query: String) async throws -> [Place] {
        do {
            let result: Search = try await fetch("/geo/v2/city/lookup", ["location":query, "range":"cn", "lang":"zh"])
            return result.location
        } catch WeatherError.empty { return [] }
    }

    func load(_ kind: SectionKind, place: Place) async throws -> Report {
        guard let lat = Double(place.lat), let lon = Double(place.lon) else { throw WeatherError.invalid }
        let point = String(format: "%.2f/%.2f", locale: Locale(identifier: "en_US_POSIX"), lat, lon)
        let params = ["lang": "zh", "localTime": "true"]
        let report: Report
        switch kind {
        case .minutes:
            // 分钟接口使用经度在前的查询参数，与 v1 路径顺序不同。
            let location = String(format: "%.2f,%.2f", locale: Locale(identifier: "en_US_POSIX"), lon, lat)
            report = try await fetch("/v7/minutely/5m", ["location": location, "lang": "zh"])
        case .air:
            report = try await fetch("/airquality/v1/current/" + point, ["lang": "zh"])
        case .alerts:
            report = try await fetch("/weatheralert/v1/current/" + point, params)
        case .now, .hours, .days:
            let endpoint = kind == .now ? "current" : (kind == .hours ? "hourly" : "daily")
            let data: WeatherResponse = try await fetch("/weather/v1/" + endpoint + "/" + point, params)
            report = data.report
        }
        guard report.usable(kind) else { throw WeatherError.empty }
        return report
    }
}

struct WeatherCache {
    var directory: URL = .applicationSupportDirectory

    private func url(_ id: UUID) -> URL {
        directory.appending(path: "weather-\(id).json")
    }

    func read(_ id: UUID) -> Snapshot {
        guard let bytes = try? Data(contentsOf: url(id)),
              var value = try? JSONDecoder().decode(Snapshot.self, from: bytes) else { return Snapshot() }
        value.rollForecasts(at: Date())
        return value
    }

    func save(_ value: Snapshot, id: UUID) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url(id), options: .atomic)
    }

    func remove(_ id: UUID) { try? FileManager.default.removeItem(at: url(id)) }
}

struct WeatherService {
    let client = QWeatherClient()
    let cache = WeatherCache()

    func refresh(place: Place, snapshot: Snapshot, force: Bool, retry: Set<SectionKind>,
                 update: @MainActor (SectionKind, Result<Snapshot.Entry, Error>) -> Void) async {
        let date = Date()
        await withTaskGroup(of: (SectionKind, Result<Snapshot.Entry, Error>).self) { group in
            for kind in SectionKind.allCases where force || retry.contains(kind) || !snapshot.fresh(kind, at: date) {
                group.addTask {
                    do {
                        let report = try await client.load(kind, place: place)
                        return (kind, .success(.init(fetched: date, report: report)))
                    } catch { return (kind, .failure(error)) }
                }
            }
            for await (kind, result) in group where !Task.isCancelled {
                await update(kind, result)
            }
        }
    }
}
