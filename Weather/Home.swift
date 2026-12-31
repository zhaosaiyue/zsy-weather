import SwiftUI

@main
struct WeatherApp: App {
    var body: some Scene { WindowGroup { Home() } }
}

struct Home: View {
    @StateObject private var model: WeatherModel
    private let preview: Bool

    init() {
        _model = StateObject(wrappedValue: WeatherModel())
        preview = false
    }

    #if DEBUG
    init(preview model: WeatherModel) {
        _model = StateObject(wrappedValue: model)
        preview = true
    }
    #endif
    @Environment(\.scenePhase) private var phase
    @State private var cities = false
    @State private var warnings = false
    @State private var swipedCity: UUID?

    private var switching: Bool {
        swipedCity != nil && swipedCity == model.prefs.selected
    }

    @ScaledMetric private var degreeSize: CGFloat = 90

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tick in
            let date = tick.date
            ScrollView {
                VStack(spacing: 16) {
                    controls
                    alertStrip(date)
                    notices
                    if !model.snapshot.entries.isEmpty {
                        hero(date)
                            .contentShape(Rectangle())
                            .simultaneousGesture(citySwipe)
                        cityIndicator
                        Forecast(data: model.snapshot, date: date).id(model.city?.id)
                        if !preview {
                            Link("天气数据 · 和风天气", destination: URL(string: "https://www.qweather.com/")!)
                            ForEach(model.snapshot.credits, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                        }
                    } else if !switching && !model.loading && !model.locating && (preview || model.service.client.configured) {
                        ContentUnavailableView {
                            Label("暂无天气数据", systemImage: "cloud.sun")
                        } description: {
                            Text("定位当前位置，或搜索国内城市")
                        } actions: {
                            Button("选择城市") { cities = true }.buttonStyle(.borderedProminent)
                        }
                    }
                }.padding()
            }
            .background { SkyBackground(condition: model.snapshot[.now]?.now?.text ?? "", date: date, night: model.snapshot.isNight(date)) }
            .refreshable { if !preview { await model.refresh(force: true) } }
            .sheet(isPresented: $cities) { CityList(model: model) }
            .sheet(isPresented: $warnings) {
                TimelineView(.periodic(from: .now, by: 60)) { time in
                    WarningList(data: model.snapshot, date: time.date)
                }
            }
            .onChange(of: date) { _, tick in
                if !preview && phase == .active { model.refreshIfDue(at: tick) }
            }
        }
        // 有缓存时也给出短暂反馈。加载中或再次滑动时，SwiftUI 会取消上一次收尾任务。
        .task(id: model.loading || model.locating ? nil : swipedCity) {
            guard let id = swipedCity, !model.loading, !model.locating else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, swipedCity == id, !model.loading, !model.locating else { return }
            swipedCity = nil
        }
        .onChange(of: model.prefs.selected) { _, id in
            if id != swipedCity { swipedCity = nil }
        }
        .onChange(of: phase, initial: true) { _, state in if !preview && state == .active { model.resume() } }
    }

    private var controls: some View {
        HStack {
            Button { cities = true } label: {
                Label {
                    Text(preview ? "北京 · 预览" : model.city?.label ?? "选择城市")
                } icon: {
                    if switching && !model.snapshot.entries.isEmpty {
                        ProgressView().controlSize(.small).accessibilityLabel("正在切换城市")
                    } else {
                        Image(systemName: model.city?.located == true ? "location.fill" : "list.bullet")
                    }
                }
                    .font(.headline).multilineTextAlignment(.leading)
            }
            Spacer()
            Button { model.locate() } label: { Label("定位", systemImage: "location").labelStyle(.iconOnly) }
                .frame(minWidth: 44, minHeight: 44)
                .background(.thinMaterial, in: Circle())
                .disabled(!model.service.client.configured)
        }.font(.title3).foregroundStyle(.primary).buttonStyle(.plain)
    }

    @ViewBuilder private var notices: some View {
        if !preview && !model.service.client.configured {
            Text(WeatherError.config.localizedDescription).font(.callout).panel()
        } else if model.snapshot.entries.isEmpty && (switching || model.loading || model.locating) {
            ProgressView(model.locating ? "正在定位" : "更新天气")
                .frame(maxWidth: .infinity, minHeight: 120)
                .contentShape(Rectangle())
                .simultaneousGesture(citySwipe)
        }
        if let message = model.message { Text(message).font(.callout).panel() }
        if !model.failures.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.failureNotices, id: \.self) { Text($0) }
            }.font(.callout).panel()
        }
        if model.message != nil || !model.failures.isEmpty {
            HStack {
                Button("重试") {
                    if model.city?.located == true { model.locate() }
                    else if model.city == nil { cities = true }
                    else { Task { await model.refresh(force: true) } }
                }
                Button("切换城市") { cities = true }
            }.buttonStyle(.bordered)
        }
    }

    // 限定在实况区，避免与逐小时滚动冲突。
    private var citySwipe: some Gesture {
        DragGesture(minimumDistance: 24).onEnded { value in
            let delta = value.translation
            guard abs(delta.width) > max(48, abs(delta.height) * 1.5),
                  let index = model.prefs.cities.firstIndex(where: { $0.id == model.prefs.selected }) else { return }
            let next = index + (delta.width < 0 ? 1 : -1)
            guard model.prefs.cities.indices.contains(next) else { return }
            let id = model.prefs.cities[next].id
            swipedCity = id
            model.select(id)
        }
    }

    @ViewBuilder private var cityIndicator: some View {
        let cities = model.prefs.cities
        if cities.count > 1, let index = cities.firstIndex(where: { $0.id == model.prefs.selected }) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    ForEach(cities) { city in
                        let selected = city.id == model.prefs.selected
                        Capsule().fill(Color.primary.opacity(selected ? 0.85 : 0.23))
                            .frame(width: selected ? 17 : 6, height: 6)
                    }
                }.fixedSize()
                Text("\(index + 1) / \(cities.count)").font(.caption)
            }.accessibilityHidden(true)
        }
    }

    @ViewBuilder private func hero(_ date: Date) -> some View {
        if let now = model.snapshot[.now]?.now {
            let today = model.snapshot[.days]?.daily?.first { $0.fxDate == LocalTime.format(date) }
            VStack(spacing: 10) {
                HStack {
                    SkyIcon(text: now.text, night: model.snapshot.isNight(date))
                    Text(now.text.unit())
                }.font(.title2.weight(.medium))
                Text(now.temp.unit("°")).font(.system(size: min(160, degreeSize), weight: .light, design: .rounded))
                if let summary = model.snapshot.outlook(at: date) {
                    Label(summary.text, systemImage: summary.icon).font(.subheadline)
                }
                Text("体感 \(now.feelsLike.unit("°"))   最高 \(today?.tempMax.unit("°") ?? "—")   最低 \(today?.tempMin.unit("°") ?? "—")")
                if let observed = LocalTime.parse(now.obsTime) {
                    Text("\(LocalTime.format(observed, "M月d日 HH:mm")) 观测").font(.caption).foregroundStyle(.secondary)
                }
            }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 8)
        } else { Text("暂无实况").panel() }
    }

    @ViewBuilder private func alertStrip(_ date: Date) -> some View {
        let active = model.snapshot.activeWarnings(date)
        if let first = active.first, let entry = model.snapshot.entries[.alerts] {
            let palette = first.bannerColors
            Button { warnings = true } label: {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                    VStack(alignment: .leading) {
                        Text(first.title).bold()
                        Text("共 \(active.count) 条 · \(LocalTime.format(entry.fetched, "M月d日 HH:mm")) 更新").font(.caption)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                }.padding().foregroundStyle(palette.text).background(palette.fill, in: RoundedRectangle(cornerRadius: 18))
            }.buttonStyle(.plain)
        }
    }
}

private extension Warning {
    var bannerColors: (fill: Color, text: Color) {
        switch signal {
        case .blue: return (Color(red: 0.05, green: 0.33, blue: 0.7), .white)
        case .yellow: return (Color(red: 1, green: 0.84, blue: 0.25), .black)
        case .orange: return (Color(red: 1, green: 0.56, blue: 0.14), .black)
        case .red: return (Color(red: 0.73, green: 0.12, blue: 0.12), .white)
        case nil: return (.indigo, .white)
        }
    }
}

struct WarningList: View {
    let data: Snapshot
    let date: Date
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List(data.activeWarnings(date)) { item in
                let content = item.content
                VStack(alignment: .leading, spacing: 12) {
                    Text(item.title).font(.headline)
                    if let sender = item.senderName { Text(sender).font(.subheadline) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("发布  " + LocalTime.warningTime(item.issuedTime))
                        Text("生效  " + LocalTime.warningTime(item.effectiveTime))
                        Text("到期  " + LocalTime.warningTime(item.expireTime))
                    }.font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    if !content.body.isEmpty {
                        Divider()
                        Text(content.body).lineSpacing(4)
                    }
                    if !content.guidance.isEmpty {
                        Divider()
                        Label("防御指南", systemImage: "shield").font(.headline)
                        ForEach(content.guidance.indices, id: \.self) { index in
                            Text(content.guidance[index]).font(.callout).lineSpacing(4)
                        }
                    }
                }.padding(.vertical, 8)
            }
            .overlay {
                if data.activeWarnings(date).isEmpty { Text("当前预警已失效") }
            }
            .navigationTitle("气象预警").toolbar { Button("完成") { dismiss() } }
        }
    }
}
