import SwiftUI

struct CityList: View {
    @ObservedObject var model: WeatherModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results = [Place]()
    @State private var hint = ""
    @State private var searching = false

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Button {
                    model.locate()
                    dismiss()
                } label: { Label("定位当前位置", systemImage: "location.fill") }
                if !model.service.client.configured {
                    Text(WeatherError.config.localizedDescription).foregroundStyle(.secondary)
                }
                if !term.isEmpty {
                    Section("搜索结果") {
                        if searching { ProgressView() }
                        if !hint.isEmpty { Text(hint).foregroundStyle(.secondary) }
                        ForEach(results) { place in
                            Button(place.label) {
                                model.add(place, query: term)
                                dismiss()
                            }
                        }
                    }
                }
                Section("我的城市") {
                    if model.prefs.cities.isEmpty { Text("搜索城市后点选添加").foregroundStyle(.secondary) }
                    ForEach(model.prefs.cities) { city in
                        Button {
                            model.select(city.id)
                            dismiss()
                        } label: {
                            SavedCity(city: city, selected: city.id == model.prefs.selected,
                                      cache: model.service.cache)
                        }.buttonStyle(.plain)
                    }.onDelete { indices in
                        let ids = indices.map { model.prefs.cities[$0].id }
                        for id in ids { model.remove(id) }
                    }
                }
            }
            .navigationTitle("城市管理")
            .searchable(text: $query, prompt: "搜索国内城市或区县")
            .toolbar { Button("完成") { dismiss() } }
            .task(id: term) { await search(term) }
        }
    }

    private func search(_ input: String) async {
        results = []
        hint = ""
        searching = false
        guard !input.isEmpty, model.service.client.configured else { return }
        searching = true
        defer { if !Task.isCancelled { searching = false } }
        do {
            try await Task.sleep(for: .milliseconds(350))
            let found = try await model.service.client.search(input)
            guard !Task.isCancelled else { return }
            results = found
            if found.isEmpty { hint = "没有找到城市，请换个关键词" }
        } catch {
            if !Task.isCancelled { hint = (error as? WeatherError ?? .network).localizedDescription }
        }
    }
}

private struct SavedCity: View {
    let city: Favorite
    let selected: Bool
    let cache: WeatherCache
    @State private var snapshot = Snapshot()
    private var observation: Current? { snapshot[.now]?.now }
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    if city.located { Image(systemName: "location.fill").accessibilityLabel("当前位置") }
                    Text(city.label).font(.headline)
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue).accessibilityLabel("已选择") }
                }
                if let time = LocalTime.parse(observation?.obsTime) {
                    Text(LocalTime.format(time, "M月d日 HH:mm") + " 观测").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer() }
            if let now = observation, let time = LocalTime.parse(now.obsTime) {
                HStack {
                    SkyIcon(text: now.text, night: snapshot.isNight(time))
                    Text(now.temp.unit("°")).monospacedDigit()
                }.font(.title2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .background(LinearGradient(colors: [.clear, .blue.opacity(selected ? 0.16 : 0.05)],
                                   startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
        .task(id: city.id) {
            snapshot = cache.read(city.id)
        }
    }
}
