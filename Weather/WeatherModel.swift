import SwiftUI
import CoreLocation

@MainActor
final class LocationService: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var timeout: Task<Void, Never>?
    private var completion: ((CLLocationCoordinate2D?) -> Void)?

    var authorized: Bool {
        manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
    }

    // 定位管理器在主线程创建，代理回调使用同一运行循环。
    func request(_ callback: @escaping (CLLocationCoordinate2D?) -> Void) {
        cancel()
        completion = callback
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.delegate = self
        timeout = Task {
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { finish(nil) }
        }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        else { locationManagerDidChangeAuthorization(manager) }
    }

    func cancel() {
        timeout?.cancel()
        completion = nil
        manager.stopUpdatingLocation()
    }

    private func finish(_ query: CLLocationCoordinate2D?) {
        let callback = completion
        cancel()
        callback?(query)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard completion != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined: break
        case .denied, .restricted: finish(nil)
        default: manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last, fix.horizontalAccuracy >= 0,
              CLLocationCoordinate2DIsValid(fix.coordinate) else { finish(nil); return }
        finish(fix.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(nil) }
}

@MainActor
final class WeatherModel: ObservableObject {
    struct Preferences: Codable {
        var cities = [Favorite]()
        var selected: UUID?
    }

    let service = WeatherService()
    private let locator = LocationService()
    private var places = [UUID: Place]()
    // 位置仅在内存中比较，重启后首次定位重新验证缓存。
    private var cachedPoint: String?
    private var locatedAt: Date?
    private var lastAttempt: Date?

    private var work: Task<Void, Never>?
    @Published private(set) var prefs: Preferences
    @Published private(set) var snapshot = Snapshot()
    @Published var message: String?
    @Published var failures = [SectionKind: String]()
    @Published var locating = false
    @Published var loading = false

    var failureNotices: [String] {
        let kinds = SectionKind.allCases.filter { failures[$0] != nil }
        var seen = Set<String>()
        return kinds.compactMap { kind in
            guard let reason = failures[kind], seen.insert(reason).inserted else { return nil }
            let names = kinds.filter { failures[$0] == reason }.map { $0.rawValue }
            return names.joined(separator: "、") + "暂未更新 · " + reason
        }
    }

    var city: Favorite? { prefs.cities.first { $0.id == prefs.selected } }

    init() {
        let data = UserDefaults.standard.data(forKey: "cities") ?? Data()
        prefs = (try? JSONDecoder().decode(Preferences.self, from: data)) ?? Preferences()
        if let city { snapshot = service.cache.read(city.id) }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(prefs), forKey: "cities")
    }

    private func stop() {
        locator.cancel()
        locating = false
        work?.cancel()
        work = nil
        loading = false
        message = nil
        failures = [:]
    }

    #if DEBUG
    init(preview: Snapshot, message: String?) {
        prefs = Preferences()
        snapshot = preview
        self.message = message
    }
    #endif

    func add(_ place: Place, query: String, located: Bool = false, force: Bool = false) {
        let existing = prefs.cities.first { $0.located == located && (located || $0.label == place.label) }
        let item = Favorite(query: located ? place.name : query, label: place.label, located: located)
        if let existing, existing.label == place.label {
            places[existing.id] = place
            select(existing.id, resolved: located, force: force)
        } else {
            if let existing { remove(existing.id, switchCity: false) }
            prefs.cities.append(item)
            places[item.id] = place
            select(item.id, resolved: located, force: force)
        }
    }

    func select(_ id: UUID?, resolved: Bool = false, force: Bool = false) {
        stop()
        prefs.selected = id
        save()
        snapshot = id.map { service.cache.read($0) } ?? Snapshot()
        lastAttempt = nil
        Task {
            guard city?.id == id else { return }
            await refresh(force: force, resolved: resolved)
        }
    }

    func remove(_ id: UUID, switchCity: Bool = true) {
        guard let index = prefs.cities.firstIndex(where: { $0.id == id }) else { return }
        if prefs.cities[index].located {
            locatedAt = nil
            cachedPoint = nil
        }
        prefs.cities.remove(at: index)
        places[id] = nil
        service.cache.remove(id)
        if prefs.selected == id && switchCity {
            select(prefs.cities.isEmpty ? nil : prefs.cities[min(index, prefs.cities.count - 1)].id)
        } else { save() }
    }

    func locate(force: Bool = true) {
        guard service.client.configured else { message = WeatherError.config.localizedDescription; return }
        stop()
        lastAttempt = Date()
        locating = true
        locator.request { [weak self] point in
            guard let self else { return }
            guard let point else {
                self.locating = false
                self.message = "定位不可用，请手动搜索国内城市"
                return
            }
            self.work = Task {
                do {
                    let locale = Locale(identifier: "en_US_POSIX")
                    let lat = String(format: "%.2f", locale: locale, point.latitude)
                    let lon = String(format: "%.2f", locale: locale, point.longitude)
                    // 坐标落在同一查询网格时，沿用已确认的城市名。
                    if let city = self.city, city.located, let known = self.places[city.id],
                       known.lat == lat, known.lon == lon {
                        self.locatedAt = Date()
                        self.locating = false
                        await self.refresh(force: force, resolved: true)
                        return
                    }
                    let query = lon + "," + lat
                    let results = try await self.service.client.search(query)
                    guard !Task.isCancelled else { return }
                    guard let place = results.first else { throw WeatherError.empty }
                    // GeoAPI 只提供地名，天气和预警使用手机定位坐标。
                    let local = Place(id: place.id, name: place.name, adm1: place.adm1,
                                      adm2: place.adm2, lat: lat, lon: lon)
                    if let current = self.city, current.located, current.label == local.label {
                        self.places[current.id] = local
                        self.locatedAt = Date()
                        self.locating = false
                        await self.refresh(force: force, resolved: true)
                    } else {
                        self.add(local, query: place.name, located: true, force: force)
                        self.locatedAt = Date()
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    self.locating = false
                    self.message = "定位查询失败，请手动搜索国内城市"
                }
            }
        }
    }

    func resume() {
        guard service.client.configured, !locating, !loading else { return }
        Task { await refresh() }
    }

    // 借用首页的分钟刻度，只在前台检查；失败后的自动重试至少间隔一个预警周期。
    func refreshIfDue(at date: Date) {
        guard service.client.configured, city != nil, !loading, !locating,
              SectionKind.allCases.contains(where: { !snapshot.fresh($0, at: date) }) else { return }
        if let lastAttempt, !failures.isEmpty || message != nil {
            let elapsed = date.timeIntervalSince(lastAttempt)
            if elapsed >= 0 && elapsed < SectionKind.alerts.lifetime { return }
        }
        resume()
    }

    func refresh(force: Bool = false, resolved: Bool = false) async {
        guard service.client.configured, let city, !locating else { return }
        if loading { await work?.value; return }
        if city.located && !resolved {
            // 自动刷新复用一个实况周期内的定位，手动刷新始终重新获取。
            let age = locatedAt.map { Date().timeIntervalSince($0) } ?? .infinity
            if force || !locator.authorized || places[city.id] == nil || age < 0 || age >= SectionKind.now.lifetime {
                locate(force: force)
                return
            }
        }
        let point = city.located ? places[city.id].map { $0.lat + "/" + $0.lon } : nil
        var moved = city.located && point != cachedPoint
        if !moved && !force && failures.isEmpty && SectionKind.allCases.allSatisfy({ snapshot.fresh($0, at: Date()) }) { return }
        lastAttempt = Date()
        loading = true
        message = nil
        work = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                let place: Place
                if let known = places[city.id] { place = known }
                else {
                    guard !city.located else { throw WeatherError.empty }
                    let matches = try await service.client.search(city.query).filter { $0.label == city.label }
                    try Task.checkCancellation()
                    guard matches.count == 1, let match = matches.first else {
                        message = "无法确认原城市，请重新搜索并选择"
                        return
                    }
                    place = match
                    places[city.id] = match
                }
                await service.refresh(place: place, snapshot: snapshot, force: force || moved, retry: Set(failures.keys)) { kind, result in
                    // 切城或删除后，旧请求即使完成也不能写入当前页面或缓存。
                    guard !Task.isCancelled, self.city?.id == city.id else { return }
                    switch result {
                    case .success(let entry):
                        let date = Date()
                        self.snapshot.rollForecasts(at: date)
                        // 新坐标首次成功后清理旧模块，全部失败时仍保留离线快照。
                        if moved {
                            self.snapshot.entries.removeAll()
                            self.cachedPoint = point
                            moved = false
                        }
                        self.snapshot.entries[kind] = entry
                        if kind == .days { self.snapshot.rollForecasts(at: date) }
                        self.failures[kind] = nil
                        do { try self.service.cache.save(self.snapshot, id: city.id) }
                        catch { self.message = "缓存写入失败" }
                    case .failure(let error):
                        self.failures[kind] = (error as? WeatherError ?? .network).localizedDescription
                    }
                }
            } catch {
                if !Task.isCancelled { message = (error as? WeatherError ?? .network).localizedDescription }
            }
        }
        await work?.value
    }
}
