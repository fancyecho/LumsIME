import SwiftUI

/// A place in the time zone database, under the name its people know it by.
struct Place: Identifiable {
    let id: String
    let zone: TimeZone
    /// The city, in the interface's language.
    let city: String
    /// All it can be found by: the city in both languages, its zone's name, and large cities nearby.
    let words: [String]

    init?(_ id: String) {
        guard let zone = TimeZone(identifier: id) else { return nil }
        let chinese = Self.names(zone, "zh-Hans"), english = Self.names(zone, "en")
        (self.id, self.zone, city) = (id, zone, (L10n.isChinese ? chinese : english)[0])
        words = chinese + english + [id] + (Self.nearby[id] ?? [])
    }

    /// The database has one city for each zone, and not always the one people would look for.
    private static let nearby = [
        "Asia/Shanghai": ["北京 Beijing", "广州 Guangzhou", "深圳 Shenzhen", "成都 Chengdu"],
        "America/Los_Angeles": ["旧金山 San Francisco", "西雅图 Seattle"],
        "America/New_York": ["华盛顿 Washington", "波士顿 Boston"],
        "Australia/Sydney": ["堪培拉 Canberra"],
        "America/Toronto": ["渥太华 Ottawa"],
    ]

    /// The city, and the zone's own name ("中国标准时间").
    private static func names(_ zone: TimeZone, _ language: String) -> [String] {
        let city = DateFormatter()
        (city.locale, city.timeZone, city.dateFormat) = (Locale(identifier: language), zone, "VVV")
        return [city.string(from: Date()), zone.localizedName(for: .generic, locale: city.locale) ?? ""]
    }

    /// Every one there is, from west to east, each city once.
    static let all: [Place] = {
        let places = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }.compactMap(Place.init)
        // (Old names of a zone have its city too: 上海 is Asia/Shanghai, Asia/Chongqing and Asia/Harbin. The one spelled like it is it.)
        return Dictionary(grouping: places, by: \.city).values
            .compactMap { same in same.first { place in place.words.contains { $0 == place.id.split(separator: "/").last?.replacingOccurrences(of: "_", with: " ") } } ?? same.first }
            .sorted { ($0.zone.secondsFromGMT(), $0.city) < ($1.zone.secondsFromGMT(), $1.city) }
    }()

    static func matching(_ text: String) -> [Place] {
        let text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? all : all.filter { place in place.words.contains { $0.localizedStandardContains(text) } }
    }

    /// The time there, as the Mac writes times.
    func time(at date: Date = Date()) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
    }

    /// How far from Greenwich it is at `date`: "GMT-5", and in summer "GMT-4".
    func distance(at date: Date = Date()) -> String {
        let minutes = zone.secondsFromGMT(for: date) / 60
        return (minutes < 0 ? "GMT-" : "GMT+") + String(abs(minutes) / 60) + (minutes % 60 == 0 ? "" : String(format: ":%02d", abs(minutes) % 60))
    }
}

/// Settings' row for the place whose time Luma keeps. It says what time it is there and which light that
/// makes, so a wrong choice shows at once.
struct TimeZoneRow: View {
    let store: PreferencesStore
    @State private var choosing = false

    var body: some View {
        LabeledContent {
            Button(title) { choosing = true }
                .popover(isPresented: $choosing, arrowEdge: .bottom) {
                    PlaceList(chosen: store.timeZone) {
                        store.setTimeZone($0)
                        choosing = false
                    }
                }
        } label: {
            Text(L10n.t("prefs.zone", fallback: "时区"))
            TimelineView(.everyMinute) { context in
                Text(L10n.f("prefs.zone.desc", fallback: "现在是 %@，用「%@」的光。夏令时会自动调整。",
                            here.time(at: context.date), LumaHour.auto.light(at: context.date, in: here.zone).title))
            }
        }
    }

    private var here: Place { store.timeZone.flatMap(Place.init) ?? PlaceList.mac }
    private var title: String { store.timeZone.flatMap(Place.init)?.city ?? L10n.t("prefs.zone.system", fallback: "跟着系统") }
}

/// Every place, to be looked through or searched.
private struct PlaceList: View {
    let chosen: String?
    let choose: (String?) -> Void
    @State private var text = ""
    @FocusState private var searching: Bool

    static var mac: Place { Place(TimeZone.autoupdatingCurrent.identifier) ?? Place("Etc/GMT")! }

    var body: some View {
        let places = Place.matching(text)
        VStack(spacing: 0) {
            TextField(L10n.t("prefs.zone.search", fallback: "搜索城市"), text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($searching)
                .onSubmit { if let first = places.first, !text.isEmpty { choose(first.id) } }
                .padding(10)
            Divider()
            ScrollViewReader { list in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if text.isEmpty { row(Self.mac, title: L10n.t("prefs.zone.system", fallback: "跟着系统"), id: nil) }
                        ForEach(places) { row($0, title: $0.city, id: $0.id) }
                    }
                    .padding(.vertical, 6)
                }
                // (Once the rows are there: as the list appears it has none to go to.)
                .task { if let chosen { list.scrollTo(chosen, anchor: .center) } }
            }
            .overlay { if places.isEmpty { Text(L10n.t("prefs.zone.none", fallback: "没有找到")).foregroundStyle(.secondary) } }
        }
        .frame(width: 300, height: 320)
        .onAppear { searching = true }
    }

    private func row(_ place: Place, title: String, id: String?) -> some View {
        Button { choose(id) } label: {
            HStack {
                Image(systemName: "checkmark").opacity(id == chosen ? 1 : 0)
                Text(title)
                Spacer()
                Text(place.time()).monospacedDigit()
                Text(place.distance()).monospacedDigit().foregroundStyle(.secondary).frame(width: 74, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(id == chosen ? .isSelected : [])
    }
}
