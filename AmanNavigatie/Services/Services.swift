import Foundation
import CoreLocation
import AVFoundation
import Network
import Combine

// MARK: - OpenStreetMap (flitsers, verkeerslichten, snelheidslimiet huidige weg)

final class OSMService {
    private let endpoints = [
        "https://overpass-api.de/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
    ]
    private var limitCache: (coordinate: CLLocationCoordinate2D, value: Double?, date: Date)?

    private struct OverpassResponse: Decodable {
        struct Element: Decodable {
            var lat: Double?
            var lon: Double?
            var tags: [String: String]?
            var geometry: [GeometryPoint]?
            struct GeometryPoint: Decodable { var lat: Double; var lon: Double }
            var center: Center?
            struct Center: Decodable { var lat: Double; var lon: Double }
        }
        var elements: [Element]
    }

    private func query(_ ql: String) async throws -> OverpassResponse {
        var lastError: Error = APIError.offline
        for endpoint in endpoints {
            do {
                var request = URLRequest(url: URL(string: endpoint)!)
                request.httpMethod = "POST"
                request.timeoutInterval = 20
                request.httpBody = "data=\(ql.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")"
                    .data(using: .utf8)
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
                return try JSONDecoder().decode(OverpassResponse.self, from: data)
            } catch { lastError = error }
        }
        throw lastError
    }

    /// Vaste flitsers + verkeerslichten rond een gebied (route-bbox of positie).
    func camerasAndLights(south: Double, west: Double, north: Double, east: Double)
        async -> (cameras: [CLLocationCoordinate2D], lights: [CLLocationCoordinate2D]) {
        let bbox = "\(south),\(west),\(north),\(east)"
        let ql = "[out:json][timeout:25];(node[\"highway\"=\"speed_camera\"](\(bbox));"
            + "node[\"highway\"=\"traffic_signals\"](\(bbox)););out body 4000;"
        guard let response = try? await query(ql) else { return ([], []) }
        var cameras: [CLLocationCoordinate2D] = []
        var lights: [CLLocationCoordinate2D] = []
        for element in response.elements {
            guard let lat = element.lat, let lon = element.lon else { continue }
            let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            if element.tags?["highway"] == "speed_camera" { cameras.append(coordinate) }
            else { lights.append(coordinate) }
        }
        return (cameras, lights)
    }

    /// Laadpalen rond positie met echte info uit OpenStreetMap (België).
    func chargers(near coordinate: CLLocationCoordinate2D, radius: Int = 8000) async -> [Place] {
        let ql = "[out:json][timeout:20];(node[\"amenity\"=\"charging_station\"]"
            + "(around:\(radius),\(coordinate.latitude),\(coordinate.longitude));"
            + "way[\"amenity\"=\"charging_station\"]"
            + "(around:\(radius),\(coordinate.latitude),\(coordinate.longitude)););"
            + "out center tags 120;"
        guard let response = try? await query(ql) else { return [] }
        return response.elements.compactMap { element in
            let lat = element.lat ?? element.center?.lat
            let lon = element.lon ?? element.center?.lon
            guard let lat, let lon else { return nil }
            let tags = element.tags ?? [:]
            let operatorName = tags["operator"] ?? tags["network"] ?? tags["brand"]
            let name = tags["name"] ?? operatorName ?? "Laadpaal"
            // Vermogen + stekkers uit socket-tags.
            var maxKW: Double?
            var connectors: [String] = []
            let socketNames = ["socket:type2": "Type 2", "socket:type2_combo": "CCS",
                               "socket:chademo": "CHAdeMO", "socket:type1": "Type 1",
                               "socket:tesla_supercharger": "Tesla Supercharger",
                               "socket:tesla_destination": "Tesla Destination"]
            for (key, label) in socketNames {
                if let count = tags[key] {
                    connectors.append("\(label) ×\(count)")
                }
                if let output = tags[key + ":output"],
                   let kw = Self.parseKW(output) {
                    maxKW = max(maxKW ?? 0, kw)
                }
            }
            if maxKW == nil, let raw = tags["maxpower"] ?? tags["output"] {
                maxKW = Self.parseKW(raw)
            }
            let capacity = tags["capacity"].flatMap { Int($0) }
            var lines: [String] = []
            if let operatorName, operatorName != name { lines.append("Operator: \(operatorName)") }
            lines.append(maxKW.map { "Vermogen: tot \(Int($0)) kW" } ?? "Vermogen: kW onbekend")
            if !connectors.isEmpty { lines.append("Stekkers: " + connectors.joined(separator: ", ")) }
            if let capacity { lines.append("Plaatsen: \(capacity)") }
            if let access = tags["access"], access != "yes" {
                lines.append("Toegang: \(access == "private" ? "privé" : access)")
            }
            if let hours = tags["opening_hours"] { lines.append("Open: \(hours)") }
            if let fee = tags["fee"] { lines.append(fee == "yes" ? "Betaald laden" : "Gratis laden") }
            // Prijs per kWh: alleen als OSM het echt vermeldt, nooit verzinnen.
            var pricePerKWh: Double?
            if let charge = tags["charge"] {
                pricePerKWh = Self.parsePricePerKWh(charge)
                if let pricePerKWh {
                    lines.append("Prijs: €\(String(format: "%.2f", pricePerKWh).replacingOccurrences(of: ".", with: ","))/kWh")
                } else {
                    lines.append("Prijs: \(charge)")
                }
            } else {
                lines.append("Prijs onbekend — hangt af van je laadpas/uitbater")
            }
            let address = [tags["addr:street"], tags["addr:housenumber"],
                           tags["addr:city"]].compactMap { $0 }.joined(separator: " ")
            return Place(name: name, address: address, latitude: lat, longitude: lon,
                         detail: lines.joined(separator: "\n"),
                         powerKW: maxKW, capacity: capacity,
                         pricePerKWh: pricePerKWh)
        }
    }

    /// "0.35 EUR/kWh", "€0,35/kWh", "0.35/kWh" -> 0.35. Anders nil.
    static func parsePricePerKWh(_ raw: String) -> Double? {
        let lower = raw.lowercased()
        guard lower.contains("kwh") else { return nil }
        let digits = lower.replacingOccurrences(of: ",", with: ".")
            .components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted)
            .first { Double($0) != nil }
        guard let digits, let value = Double(digits), value > 0, value < 5 else { return nil }
        return value
    }

    static func parseKW(_ raw: String) -> Double? {
        let cleaned = raw.lowercased().replacingOccurrences(of: "kw", with: "")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        guard let value = Double(cleaned), value > 0 else { return nil }
        // OSM noteert soms watt (150000) i.p.v. kW.
        return value > 1000 ? value / 1000 : value
    }

    /// Snelheidslimiet van de weg waar hij nu staat (km/u), nil als onbekend.
    /// Nooit gokken: alleen echte OSM-waarden.
    func currentSpeedLimit(at coordinate: CLLocationCoordinate2D, force: Bool = false) async -> Double? {
        if !force, let cache = limitCache,
           cache.coordinate.distance(to: coordinate) < 60,
           Date().timeIntervalSince(cache.date) < (cache.value == nil ? 45 : 120) {
            return cache.value
        }
        for radius in [40, 80] {
            let ql = "[out:json][timeout:15];way(around:\(radius),\(coordinate.latitude),\(coordinate.longitude))"
                + "[\"highway\"][\"maxspeed\"];out tags geom 20;"
            if let response = try? await query(ql) {
                var best: (distance: Double, limit: Double)?
                for element in response.elements {
                    guard let tags = element.tags,
                          let limit = Self.parseMaxspeed(tags) else { continue }
                    let points = (element.geometry ?? []).map {
                        CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)
                    }
                    let distance = points.map { $0.distance(to: coordinate) }.min() ?? .infinity
                    if best == nil || distance < best!.distance { best = (distance, limit) }
                }
                if let best {
                    limitCache = (coordinate, best.limit, Date())
                    return best.limit
                }
            }
        }
        limitCache = (coordinate, nil, Date())
        return nil
    }

    static func parseMaxspeed(_ tags: [String: String]) -> Double? {
        let raw = tags["maxspeed"] ?? tags["zone:maxspeed"] ?? tags["maxspeed:zone"]
            ?? tags["maxspeed:type"]
        guard var value = raw?.trimmingCharacters(in: .whitespaces).lowercased() else { return nil }
        let zones: [String: Double] = [
            "be:urban": 50, "be:motorway": 120, "be:living_street": 20,
            "be:zone30": 30, "zone30": 30, "be:zone50": 50,
        ]
        if let zone = zones[value] { return zone }
        if value.hasPrefix("be:") { value = String(value.dropFirst(3)) }
        let mph = value.contains("mph")
        let digits = value.filter { $0.isNumber || $0 == "." }
        guard let number = Double(digits), number > 0, number <= 200 else { return nil }
        return mph ? number * 1.60934 : number
    }
}

// MARK: - Weer (Open-Meteo, geen sleutel nodig)

struct WeatherInfo: Equatable {
    var temperature: Double
    var code: Int
    var label: String {
        switch code {
        case 0: return "Helder"
        case 1, 2: return "Licht bewolkt"
        case 3: return "Bewolkt"
        case 45, 48: return "Mist"
        case 51, 53, 55: return "Motregen"
        case 61, 63, 65, 80, 81, 82: return "Regen"
        case 71, 73, 75, 77, 85, 86: return "Sneeuw"
        case 95, 96, 99: return "Onweer"
        default: return "Weer"
        }
    }
    var symbol: String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 61, 63, 65, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
    var icyRisk: Bool { temperature <= 1 && [51, 53, 55, 61, 63, 65, 71, 73, 75, 80, 81, 82].contains(code) }
}

final class WeatherService {
    private struct Response: Decodable {
        struct Current: Decodable {
            var temperature_2m: Double
            var weather_code: Int
        }
        var current: Current
    }
    func weather(at coordinate: CLLocationCoordinate2D) async -> WeatherInfo? {
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(coordinate.latitude)"
            + "&longitude=\(coordinate.longitude)&current=temperature_2m,weather_code")!
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        return WeatherInfo(temperature: decoded.current.temperature_2m, code: decoded.current.weather_code)
    }
}

// MARK: - Stem (Nederlands)

@MainActor
final class SpeechService {
    private let synthesizer = AVSpeechSynthesizer()
    private var lastSpoken: [String: Date] = [:]
    var enabled = true
    var languageCode: String = "nl"

    func speak(_ text: String, key: String? = nil, minInterval: TimeInterval = 0) {
        guard enabled, !text.isEmpty else { return }
        if let key, let last = lastSpoken[key], Date().timeIntervalSince(last) < minInterval { return }
        if let key { lastSpoken[key] = Date() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt,
                                                         options: [.duckOthers, .mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        let locale = Languages.def(languageCode).ttsLocale
        utterance.voice = AVSpeechSynthesisVoice(language: locale)
            ?? AVSpeechSynthesisVoice(language: "nl-BE")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}

// MARK: - Locatie

@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var coordinate: CLLocationCoordinate2D?
    @Published var course: Double = -1          // graden, -1 = onbekend
    @Published var heading: Double = -1
    @Published var speedKmh: Double = 0
    @Published var accuracy: Double = -1
    @Published var authorized = false
    @Published var denied = false
    @Published var reducedAccuracy = false
    var onUpdate: ((CLLocation) -> Void)?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        if let cached = manager.location { apply(cached) }
    }

    func start() {
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    private func apply(_ location: CLLocation) {
        coordinate = location.coordinate
        if location.course >= 0 { course = location.course }
        speedKmh = max(0, location.speed * 3.6)
        accuracy = location.horizontalAccuracy
        onUpdate?(location)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { if let last = locations.last { apply(last) } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        MainActor.assumeIsolated { if newHeading.trueHeading >= 0 { heading = newHeading.trueHeading } }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            authorized = manager.authorizationStatus == .authorizedWhenInUse
                || manager.authorizationStatus == .authorizedAlways
            denied = manager.authorizationStatus == .denied
                || manager.authorizationStatus == .restricted
            reducedAccuracy = manager.accuracyAuthorization == .reducedAccuracy
            if authorized { start() }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - Verbinding

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published var isOnline = true
    @Published var connectionType = "Onbekend"
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                self?.isOnline = path.status == .satisfied
                if path.usesInterfaceType(.wifi) { self?.connectionType = "Wifi" }
                else if path.usesInterfaceType(.cellular) { self?.connectionType = "Mobiel netwerk" }
                else if path.usesInterfaceType(.wiredEthernet) { self?.connectionType = "Kabel" }
                else { self?.connectionType = path.status == .satisfied ? "Verbonden" : "Offline" }
            }
        }
        monitor.start(queue: DispatchQueue(label: "aman.network"))
    }
}
