import Foundation
import CoreLocation
import SwiftUI

// MARK: - Plaatsen

struct Place: Codable, Identifiable, Equatable, Hashable {
    var id: String { "\(name)|\(latitude)|\(longitude)" }
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var detail: String? = nil      // extra info (laadpaal/tankstation)
    var powerKW: Double? = nil     // max laadvermogen kW
    var capacity: Int? = nil       // aantal plaatsen
    var pricePerKWh: Double? = nil // €/kWh als bekend (nooit verzonnen)
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    func distance(from other: CLLocationCoordinate2D?) -> Double? {
        guard let other else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }
}

/// Formaat van de oude web-shell store (UserDefaults "aman.webStore"),
/// zodat token/Thuis/Werk/favorieten behouden blijven bij installeren over v8.
struct LegacyPlace: Decodable {
    var name: String?
    var address: String?
    var lat: Double?
    var lon: Double?
    var lng: Double?
    var latitude: Double?
    var longitude: Double?
    var place: Place? {
        let la = lat ?? latitude
        let lo = lon ?? lng ?? longitude
        guard let la, let lo else { return nil }
        return Place(name: name ?? "Plaats", address: address ?? "", latitude: la, longitude: lo)
    }
}

struct LegacyStore: Decodable {
    var token: String?
    var favorites: [LegacyPlace]?
    var recents: [LegacyPlace]?
    var home: LegacyPlace?
    var work: LegacyPlace?
    var parked: LegacyPlace?
    var voice: Bool?
    var light: String?
    var cameras: Bool?
    var trafficLights: Bool?
    var speedWarn: Bool?
    var breakReminder: Bool?
    var autoFasterRoute: Bool?
    var mapStyle: String?
    var directNav: Bool?
    var avoidMotorway: Bool?
    var avoidToll: Bool?
    var avoidFerry: Bool?
    var orientation: String?
    var units: String?
    var brands: [String]?
    var lastPos: LegacyPlace?
}

// MARK: - Instellingen

enum MapMode: String, Codable, CaseIterable { case standard3D, satellite }
enum LightMode: String, Codable, CaseIterable {
    case auto, day, dusk, night
    var label: String {
        switch self {
        case .auto: return "Automatisch"
        case .day: return "Dag"
        case .dusk: return "Schemering"
        case .night: return "Nacht"
        }
    }
    /// Mapbox Standard lightPreset voor dit moment.
    var preset: String {
        switch self {
        case .day: return "day"
        case .dusk: return "dusk"
        case .night: return "night"
        case .auto:
            let hour = Calendar.current.component(.hour, from: Date())
            switch hour {
            case 7..<18: return "day"
            case 18..<21: return "dusk"
            case 5..<7: return "dawn"
            default: return "night"
            }
        }
    }
    var isDark: Bool { preset == "dusk" || preset == "night" }
}
enum OrientationMode: String, Codable, CaseIterable {
    case heading, north
    var label: String { self == .heading ? "Rijrichting boven" : "Noorden boven" }
}
enum UnitsMode: String, Codable, CaseIterable {
    case km, mph
    var label: String { self == .km ? "km/u" : "mph" }
}

struct Settings: Codable, Equatable {
    var mapMode: MapMode = .standard3D
    var light: LightMode = .auto
    var voice: Bool = true
    var directNav: Bool = false
    var autoFasterRoute: Bool = true
    var avoidMotorway: Bool = false
    var avoidToll: Bool = false
    var avoidFerry: Bool = false
    var orientation: OrientationMode = .heading
    var units: UnitsMode = .km
    var cameras: Bool = true
    var trafficLights: Bool = true
    var speedWarn: Bool = true
    var breakReminder: Bool = true
}

// MARK: - Talen (stem, zoeken, route-aanwijzingen, kaartlabels)

struct LanguageDef: Identifiable, Equatable {
    var id: String { code }
    let code: String        // Mapbox/ISO-code
    let name: String        // Nederlandse naam
    let ttsLocale: String   // AVSpeechSynthesisVoice locale
}

enum Languages {
    static let all: [LanguageDef] = [
        .init(code: "nl", name: "Nederlands", ttsLocale: "nl-BE"),
        .init(code: "fr", name: "Frans", ttsLocale: "fr-BE"),
        .init(code: "en", name: "Engels", ttsLocale: "en-US"),
        .init(code: "de", name: "Duits", ttsLocale: "de-DE"),
        .init(code: "es", name: "Spaans", ttsLocale: "es-ES"),
        .init(code: "it", name: "Italiaans", ttsLocale: "it-IT"),
        .init(code: "pt", name: "Portugees", ttsLocale: "pt-PT"),
        .init(code: "tr", name: "Turks", ttsLocale: "tr-TR"),
        .init(code: "ar", name: "Arabisch", ttsLocale: "ar-SA"),
        .init(code: "pl", name: "Pools", ttsLocale: "pl-PL"),
        .init(code: "ro", name: "Roemeens", ttsLocale: "ro-RO"),
        .init(code: "ru", name: "Russisch", ttsLocale: "ru-RU"),
        .init(code: "uk", name: "Oekraïens", ttsLocale: "uk-UA"),
        .init(code: "el", name: "Grieks", ttsLocale: "el-GR"),
        .init(code: "sq", name: "Albanees", ttsLocale: "sq-AL"),
        .init(code: "bg", name: "Bulgaars", ttsLocale: "bg-BG"),
        .init(code: "hr", name: "Kroatisch", ttsLocale: "hr-HR"),
        .init(code: "cs", name: "Tsjechisch", ttsLocale: "cs-CZ"),
        .init(code: "da", name: "Deens", ttsLocale: "da-DK"),
        .init(code: "sv", name: "Zweeds", ttsLocale: "sv-SE"),
        .init(code: "no", name: "Noors", ttsLocale: "nb-NO"),
        .init(code: "fi", name: "Fins", ttsLocale: "fi-FI"),
        .init(code: "hu", name: "Hongaars", ttsLocale: "hu-HU"),
        .init(code: "sk", name: "Slowaaks", ttsLocale: "sk-SK"),
        .init(code: "sl", name: "Sloveens", ttsLocale: "sl-SI"),
        .init(code: "et", name: "Ests", ttsLocale: "et-EE"),
        .init(code: "lv", name: "Lets", ttsLocale: "lv-LV"),
        .init(code: "lt", name: "Litouws", ttsLocale: "lt-LT"),
        .init(code: "ga", name: "Iers", ttsLocale: "ga-IE"),
        .init(code: "mt", name: "Maltees", ttsLocale: "mt-MT"),
    ]
    static func def(_ code: String) -> LanguageDef {
        all.first { $0.code == code } ?? all[0]
    }
    /// Directions API ondersteunt niet elke code; val terug op Engels.
    static func directionsCode(_ code: String) -> String {
        let supported: Set<String> = ["nl","fr","en","de","es","it","pt","tr","ar",
            "pl","ro","ru","uk","el","bg","hr","cs","da","sv","no","fi","hu",
            "sk","sl","et","lv","lt"]
        return supported.contains(code) ? code : "en"
    }
}

// MARK: - Categorieën en winkelmerken

struct CategoryDef: Identifiable, Equatable {
    let id: String            // canonieke Mapbox-id
    let fallbacks: [String]
    let searchTerm: String
    let label: String
    let symbol: String
    let color: Color
}

enum Categories {
    static let all: [CategoryDef] = [
        .init(id: "charging_station", fallbacks: [], searchTerm: "laadpaal",
              label: "Laadpalen", symbol: "bolt.fill", color: .green),
        .init(id: "gas_station", fallbacks: [], searchTerm: "tankstation",
              label: "Tankstations", symbol: "fuelpump.fill", color: .orange),
        .init(id: "parking", fallbacks: [], searchTerm: "parkeren",
              label: "Parkeren", symbol: "parkingsign", color: .blue),
        .init(id: "grocery", fallbacks: ["supermarket", "food_and_drink_stores"],
              searchTerm: "supermarkt", label: "Supermarkt",
              symbol: "cart.fill", color: .purple),
        .init(id: "restaurant", fallbacks: ["food_and_drink"], searchTerm: "restaurant",
              label: "Restaurant", symbol: "fork.knife", color: .red),
        .init(id: "pharmacy", fallbacks: [], searchTerm: "apotheek",
              label: "Apotheek", symbol: "cross.case.fill", color: .teal),
    ]
    static func def(_ id: String) -> CategoryDef? { all.first { $0.id == id } }
}

struct BrandDef: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let group: String
    let color: Color
    var initial: String { String(name.prefix(1)) }
}

enum Brands {
    static let groups = ["Supermarkten", "Drogisterij & voordeel",
                         "Wonen & doe-het-zelf", "Elektro & multimedia", "Sport"]
    static let all: [BrandDef] = [
        .init(name: "Lidl", group: groups[0], color: .blue),
        .init(name: "Aldi", group: groups[0], color: .indigo),
        .init(name: "Colruyt", group: groups[0], color: .orange),
        .init(name: "Delhaize", group: groups[0], color: .red),
        .init(name: "Carrefour", group: groups[0], color: .blue),
        .init(name: "Albert Heijn", group: groups[0], color: .cyan),
        .init(name: "Jumbo", group: groups[0], color: .yellow),
        .init(name: "Okay", group: groups[0], color: .green),
        .init(name: "Spar", group: groups[0], color: .green),
        .init(name: "Intermarché", group: groups[0], color: .red),
        .init(name: "Makro", group: groups[0], color: .blue),
        .init(name: "Kruidvat", group: groups[1], color: .red),
        .init(name: "Action", group: groups[1], color: .blue),
        .init(name: "Hema", group: groups[1], color: .red),
        .init(name: "Zeeman", group: groups[1], color: .yellow),
        .init(name: "Wibra", group: groups[1], color: .purple),
        .init(name: "Blokker", group: groups[1], color: .orange),
        .init(name: "IKEA", group: groups[2], color: .blue),
        .init(name: "Gamma", group: groups[2], color: .orange),
        .init(name: "Hubo", group: groups[2], color: .green),
        .init(name: "Brico", group: groups[2], color: .red),
        .init(name: "Dreamland", group: groups[2], color: .purple),
        .init(name: "MediaMarkt", group: groups[3], color: .red),
        .init(name: "Fnac", group: groups[3], color: .yellow),
        .init(name: "Vanden Borre", group: groups[3], color: .blue),
        .init(name: "Electro Depot", group: groups[3], color: .teal),
        .init(name: "Decathlon", group: groups[4], color: .blue),
    ]
    /// Hele-woord-match op genormaliseerde naam: "Colruyt Laagste Prijzen" ja, "Aldiana" nee.
    static func matches(placeName: String, brand: String) -> Bool {
        func norm(_ s: String) -> String {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .lowercased()
        }
        let words = norm(placeName).components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let brandWords = norm(brand).components(separatedBy: " ").filter { !$0.isEmpty }
        guard let first = brandWords.first else { return false }
        return words.contains(first)
    }
}

// MARK: - Markers op de kaart

struct MapMarker: Identifiable, Equatable {
    var id: String { "\(kind)|\(place.id)" }
    var place: Place
    var kind: String          // categorie-id of "brand:Lidl" of "pin"
    var symbol: String
    var color: Color
    var initial: String? = nil
}

// MARK: - Routes

struct LaneInfo: Equatable {
    var indications: [String]
    var valid: Bool
}

struct JunctionInfo: Equatable {
    var trafficSignal = false
    var stopSign = false
    var yieldSign = false
    var railwayCrossing = false
    var any: Bool { trafficSignal || stopSign || yieldSign || railwayCrossing }
}

struct RouteStep: Equatable {
    var instruction: String
    var streetName: String
    var distance: Double                 // meters
    var maneuverType: String
    var modifier: String?
    var location: CLLocationCoordinate2D
    var geometryIndex: Int               // index in route-coördinaten
    var lanes: [LaneInfo] = []
    var junction = JunctionInfo()
    static func == (a: RouteStep, b: RouteStep) -> Bool {
        a.instruction == b.instruction && a.geometryIndex == b.geometryIndex
    }
}

struct RouteOption: Identifiable, Equatable {
    var id = UUID()
    var label: String = ""
    var coordinates: [CLLocationCoordinate2D]
    var distance: Double
    var duration: Double
    var steps: [RouteStep]
    var maxspeeds: [Double?]             // per segment, km/u
    var congestion: [String?]            // per segment
    var arrival: Date { Date().addingTimeInterval(duration) }
    static func == (a: RouteOption, b: RouteOption) -> Bool { a.id == b.id }
}

// MARK: - Formatteren

enum Format {
    static func distance(_ meters: Double, units: UnitsMode) -> String {
        if units == .mph {
            let miles = meters / 1609.34
            if miles < 0.1 { return "\(Int((meters * 3.28084 / 10).rounded() * 10)) ft" }
            return String(format: "%.1f mi", miles).replacingOccurrences(of: ".", with: ",")
        }
        if meters < 950 { return "\(Int((meters / 10).rounded() * 10)) m" }
        let km = meters / 1000
        return (km < 10 ? String(format: "%.1f", km) : String(format: "%.0f", km))
            .replacingOccurrences(of: ".", with: ",") + " km"
    }
    static func duration(_ seconds: Double) -> String {
        let min = Int((seconds / 60).rounded())
        if min < 60 { return "\(max(min, 1)) min" }
        return "\(min / 60) u \(String(format: "%02d", min % 60)) min"
    }
    static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_BE")
        f.dateFormat = "H:mm"
        return f.string(from: date)
    }
    static func speed(kmh: Double, units: UnitsMode) -> Int {
        Int((units == .mph ? kmh * 0.621371 : kmh).rounded())
    }
}

extension CLLocationCoordinate2D {
    func distance(to other: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }
}
