import Foundation
import CoreLocation
import Combine

/// Centrale opslag. Leest bij eerste start de oude web-shell store
/// (UserDefaults "aman.webStore") zodat token, Thuis/Werk, favorieten,
/// recent en instellingen behouden blijven bij installeren over v8.
@MainActor
final class AppStore: ObservableObject {
    @Published var token: String = "" { didSet { persist() } }
    @Published var settings = Settings() { didSet { persist() } }
    @Published var home: Place? { didSet { persist() } }
    @Published var work: Place? { didSet { persist() } }
    @Published var parked: Place? { didSet { persist() } }
    @Published var favorites: [Place] = [] { didSet { persist() } }
    @Published var recents: [Place] = [] { didSet { persist() } }
    @Published var activeBrands: Set<String> = [] { didSet { persist() } }
    @Published var language: String = "nl" { didSet { persist() } }
    @Published var lastPosition: CLLocationCoordinate2D?

    private let defaults = UserDefaults.standard
    private let nativeKey = "aman.nativeStore.v9"
    private let legacyKey = "aman.webStore"
    private var loading = true

    private struct Snapshot: Codable {
        var token: String
        var settings: Settings
        var home: Place?
        var work: Place?
        var parked: Place?
        var favorites: [Place]
        var recents: [Place]
        var activeBrands: [String]
        var language: String?
        var lastLat: Double?
        var lastLng: Double?
    }

    init() {
        if let data = defaults.data(forKey: nativeKey),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            token = snap.token
            settings = snap.settings
            home = snap.home; work = snap.work; parked = snap.parked
            favorites = snap.favorites; recents = snap.recents
            activeBrands = Set(snap.activeBrands)
            language = snap.language ?? "nl"
            if let la = snap.lastLat, let lo = snap.lastLng {
                lastPosition = CLLocationCoordinate2D(latitude: la, longitude: lo)
            }
        } else if let legacy = loadLegacy() {
            importLegacy(legacy)
        }
        // Herstel-import: wie v9 al startte vóór deze fix heeft een native
        // snapshot zonder plaatsen. Vul ontbrekende plaatsen alsnog aan uit
        // de oude web-store, zonder token/instellingen te overschrijven.
        if home == nil || work == nil || favorites.isEmpty,
           let legacy = loadLegacy() {
            if token.isEmpty { token = legacy.token ?? "" }
            if home == nil { home = legacy.home?.place }
            if work == nil { work = legacy.work?.place }
            if parked == nil { parked = legacy.parked?.place }
            if favorites.isEmpty {
                favorites = (legacy.favorites ?? []).compactMap(\.place)
            }
            if recents.isEmpty {
                recents = (legacy.recents ?? []).compactMap(\.place)
            }
            if activeBrands.isEmpty { activeBrands = Set(legacy.brands ?? []) }
        }
        loading = false
        persist()
    }

    private func loadLegacy() -> LegacyStore? {
        guard let json = defaults.string(forKey: legacyKey),
              let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(LegacyStore.self, from: data)
    }

    private func importLegacy(_ l: LegacyStore) {
        token = l.token ?? ""
        home = l.home?.place
        work = l.work?.place
        parked = l.parked?.place
        favorites = (l.favorites ?? []).compactMap(\.place)
        recents = (l.recents ?? []).compactMap(\.place)
        activeBrands = Set(l.brands ?? [])
        if let p = l.lastPos?.place { lastPosition = p.coordinate }
        var s = Settings()
        s.voice = l.voice ?? true
        s.cameras = l.cameras ?? true
        s.trafficLights = l.trafficLights ?? true
        s.speedWarn = l.speedWarn ?? true
        s.breakReminder = l.breakReminder ?? true
        s.autoFasterRoute = l.autoFasterRoute ?? true
        s.directNav = l.directNav ?? false
        s.avoidMotorway = l.avoidMotorway ?? false
        s.avoidToll = l.avoidToll ?? false
        s.avoidFerry = l.avoidFerry ?? false
        s.mapMode = l.mapStyle == "satellite" ? .satellite : .standard3D
        s.light = LightMode(rawValue: l.light ?? "auto") ?? .auto
        s.orientation = OrientationMode(rawValue: l.orientation ?? "heading") ?? .heading
        s.units = UnitsMode(rawValue: l.units ?? "km") ?? .km
        settings = s
    }

    private func persist() {
        guard !loading else { return }
        let snap = Snapshot(token: token, settings: settings, home: home, work: work,
                            parked: parked, favorites: favorites, recents: recents,
                            activeBrands: Array(activeBrands), language: language,
                            lastLat: lastPosition?.latitude, lastLng: lastPosition?.longitude)
        if let data = try? JSONEncoder().encode(snap) {
            defaults.set(data, forKey: nativeKey)
        }
    }

    func rememberPosition(_ coordinate: CLLocationCoordinate2D) {
        lastPosition = coordinate
        persist()
    }

    func addRecent(_ place: Place) {
        recents.removeAll { $0.id == place.id }
        recents.insert(place, at: 0)
        if recents.count > 20 { recents = Array(recents.prefix(20)) }
    }

    func isFavorite(_ place: Place) -> Bool { favorites.contains { $0.id == place.id } }

    func toggleFavorite(_ place: Place) {
        if isFavorite(place) { favorites.removeAll { $0.id == place.id } }
        else { favorites.append(place) }
    }

    var hasValidToken: Bool { token.hasPrefix("pk.") }
}
