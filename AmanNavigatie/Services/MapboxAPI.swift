import Foundation
import CoreLocation

enum APIError: LocalizedError {
    case offline, token, noResults, server(String)
    var errorDescription: String? {
        switch self {
        case .offline: return "Geen internetverbinding. Kaart en routes hebben internet nodig."
        case .token: return "Mapbox-token geweigerd. Controleer je publieke token (pk.) in Instellingen → Account."
        case .noResults: return "Niets gevonden."
        case .server(let m): return m
        }
    }
}

/// Alle Mapbox-web-API's: Search Box (zoeken/categorieën) en Directions.
/// De kaart zelf draait native via de Maps SDK; dit is alleen data.
final class MapboxAPI {
    var token: String = ""
    var language: String = "nl"
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()
    private var sessionToken = UUID().uuidString
    private(set) var lastSuccess: Date?
    private(set) var lastRouteSuccess: Date?
    private(set) var lastSearchSuccess: Date?

    private func get(_ url: URL) async throws -> Data {
        var lastError: Error = APIError.offline
        for attempt in 0..<2 {
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse else { throw APIError.offline }
                if http.statusCode == 401 || http.statusCode == 403 { throw APIError.token }
                guard (200..<300).contains(http.statusCode) else {
                    throw APIError.server("Mapbox gaf een fout (\(http.statusCode)). Probeer opnieuw.")
                }
                lastSuccess = Date()
                return data
            } catch let error as APIError {
                if case .token = error { throw error }
                lastError = error
            } catch {
                lastError = APIError.offline
            }
            if attempt == 0 { try? await Task.sleep(nanoseconds: 600_000_000) }
        }
        throw lastError
    }

    private func url(_ path: String, _ params: [String: String]) -> URL {
        var components = URLComponents(string: "https://api.mapbox.com" + path)!
        var items = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(URLQueryItem(name: "access_token", value: token))
        components.queryItems = items
        return components.url!
    }

    // MARK: Zoeken (Search Box suggest + retrieve)

    private struct SuggestResponse: Decodable {
        struct Suggestion: Decodable {
            var name: String
            var mapbox_id: String
            var full_address: String?
            var place_formatted: String?
            var distance: Double?
        }
        var suggestions: [Suggestion]
    }
    private struct RetrieveResponse: Decodable {
        struct Feature: Decodable {
            struct Geometry: Decodable { var coordinates: [Double] }
            struct Properties: Decodable {
                var name: String?
                var full_address: String?
                var place_formatted: String?
            }
            var geometry: Geometry
            var properties: Properties
        }
        var features: [Feature]
    }

    /// Eén zoekopdracht: suggesties meteen ophalen (retrieve) zodat er
    /// coördinaten zijn. Alleen België (bewuste keuze van Amaŋ).
    func search(_ query: String, near: CLLocationCoordinate2D?) async throws -> [Place] {
        var params = ["q": query, "language": language, "limit": "10",
                      "country": "be",
                      "session_token": sessionToken,
                      "types": "address,street,place,locality,neighborhood,poi"]
        if let near { params["proximity"] = "\(near.longitude),\(near.latitude)" }
        let data = try await get(url("/search/searchbox/v1/suggest", params))
        let decoded = try JSONDecoder().decode(SuggestResponse.self, from: data)
        lastSearchSuccess = Date()
        // Dichtstbijzijnde eerst (relevantie voor straatnamen in eigen buurt).
        let ordered = decoded.suggestions.sorted {
            ($0.distance ?? .greatestFiniteMagnitude) < ($1.distance ?? .greatestFiniteMagnitude)
        }
        var places: [Place] = []
        for suggestion in ordered.prefix(8) {
            if let place = try? await retrieve(id: suggestion.mapbox_id, fallbackName: suggestion.name) {
                places.append(place)
            }
        }
        // Search Box-sessie eindigt na retrieve; nieuwe sessie voor volgende zoekopdracht.
        sessionToken = UUID().uuidString
        return places
    }

    private func retrieve(id: String, fallbackName: String) async throws -> Place {
        let safeId = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let data = try await get(url("/search/searchbox/v1/retrieve/\(safeId)",
                                     ["session_token": sessionToken]))
        let decoded = try JSONDecoder().decode(RetrieveResponse.self, from: data)
        guard let feature = decoded.features.first,
              feature.geometry.coordinates.count >= 2 else { throw APIError.noResults }
        return Place(name: feature.properties.name ?? fallbackName,
                     address: feature.properties.full_address ?? feature.properties.place_formatted ?? "",
                     latitude: feature.geometry.coordinates[1],
                     longitude: feature.geometry.coordinates[0])
    }

    // MARK: Categorieën

    private struct CategoryResponse: Decodable {
        struct Feature: Decodable {
            struct Geometry: Decodable { var coordinates: [Double] }
            struct Properties: Decodable {
                var name: String?
                var full_address: String?
                var place_formatted: String?
            }
            var geometry: Geometry
            var properties: Properties
        }
        var features: [Feature]
    }

    func category(_ id: String, near: CLLocationCoordinate2D, limit: Int = 25) async throws -> [Place] {
        let data = try await get(url("/search/searchbox/v1/category/\(id)",
            ["language": language, "country": "be", "limit": "\(limit)",
             "proximity": "\(near.longitude),\(near.latitude)"]))
        let decoded = try JSONDecoder().decode(CategoryResponse.self, from: data)
        lastSearchSuccess = Date()
        return decoded.features.compactMap { f in
            guard f.geometry.coordinates.count >= 2, let name = f.properties.name else { return nil }
            return Place(name: name,
                         address: f.properties.full_address ?? f.properties.place_formatted ?? "",
                         latitude: f.geometry.coordinates[1],
                         longitude: f.geometry.coordinates[0])
        }
    }

    /// Categorie met terugvalketen: primaire id → alternatieve ids → zoekterm.
    func categoryPlaces(_ def: CategoryDef, near: CLLocationCoordinate2D) async throws -> [Place] {
        for id in [def.id] + def.fallbacks {
            if let places = try? await category(id, near: near), !places.isEmpty {
                return places
            }
        }
        let places = try await search(def.searchTerm, near: near)
        if places.isEmpty { throw APIError.noResults }
        return places
    }

    /// Winkelmerk: suggest op merknaam + categorie grocery gefilterd op naam.
    func brandPlaces(_ brand: BrandDef, near: CLLocationCoordinate2D) async throws -> [Place] {
        var found: [Place] = []
        if let byName = try? await search(brand.name, near: near) {
            found += byName.filter { Brands.matches(placeName: $0.name, brand: brand.name) }
        }
        if let grocery = try? await category("grocery", near: near, limit: 25) {
            found += grocery.filter { Brands.matches(placeName: $0.name, brand: brand.name) }
        }
        var seen = Set<String>()
        return found.filter { place in
            let key = "\(Int(place.latitude * 10000))|\(Int(place.longitude * 10000))"
            return seen.insert(key).inserted
        }.prefix(20).map { $0 }
    }

    // MARK: Routes (Directions, driving-traffic)

    private struct DirectionsResponse: Decodable {
        struct Route: Decodable {
            struct Geometry: Decodable { var coordinates: [[Double]] }
            struct Leg: Decodable {
                struct Annotation: Decodable {
                    var maxspeed: [Maxspeed]?
                    var congestion: [String?]?
                }
                struct Maxspeed: Decodable {
                    var speed: Double?
                    var unit: String?
                    var unknown: Bool?
                    var none: Bool?
                }
                struct Step: Decodable {
                    struct Maneuver: Decodable {
                        var type: String
                        var modifier: String?
                        var instruction: String
                        var location: [Double]
                    }
                    struct Intersection: Decodable {
                        struct Lane: Decodable {
                            var indications: [String]?
                            var valid: Bool?
                        }
                        var lanes: [Lane]?
                        var traffic_signal: Bool?
                        var stop_sign: Bool?
                        var yield_sign: Bool?
                        var railway_crossing: Bool?
                    }
                    var name: String?
                    var distance: Double
                    var maneuver: Maneuver
                    var intersections: [Intersection]?
                }
                var annotation: Annotation?
                var steps: [Step]
            }
            var distance: Double
            var duration: Double
            var geometry: Geometry
            var legs: [Leg]
        }
        var routes: [Route]
    }

    func routes(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D,
                settings: Settings, alternatives: Bool = true) async throws -> [RouteOption] {
        var exclude: [String] = []
        if settings.avoidMotorway { exclude.append("motorway") }
        if settings.avoidToll { exclude.append("toll") }
        if settings.avoidFerry { exclude.append("ferry") }
        return try await fetchRoutes(from: from, to: to, exclude: exclude, alternatives: alternatives)
    }

    func routesAvoidingMotorway(from: CLLocationCoordinate2D,
                                to: CLLocationCoordinate2D) async throws -> [RouteOption] {
        try await fetchRoutes(from: from, to: to, exclude: ["motorway"], alternatives: false)
    }

    private func fetchRoutes(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D,
                             exclude: [String], alternatives: Bool) async throws -> [RouteOption] {
        let coords = "\(from.longitude),\(from.latitude);\(to.longitude),\(to.latitude)"
        var params: [String: String] = [
            "alternatives": alternatives ? "true" : "false",
            "geometries": "geojson", "overview": "full", "steps": "true",
            "language": Languages.directionsCode(language), "annotations": "maxspeed,congestion",
            "voice_instructions": "false", "banner_instructions": "false",
        ]
        if !exclude.isEmpty { params["exclude"] = exclude.joined(separator: ",") }
        let data = try await get(url("/directions/v5/mapbox/driving-traffic/\(coords)", params))
        let decoded = try JSONDecoder().decode(DirectionsResponse.self, from: data)
        lastRouteSuccess = Date()
        guard !decoded.routes.isEmpty else { throw APIError.noResults }
        return decoded.routes.map { route in
            let coordinates = route.geometry.coordinates.compactMap { pair -> CLLocationCoordinate2D? in
                guard pair.count >= 2 else { return nil }
                return CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
            }
            var steps: [RouteStep] = []
            var maxspeeds: [Double?] = []
            var congestion: [String?] = []
            for leg in route.legs {
                for entry in leg.annotation?.maxspeed ?? [] {
                    if let speed = entry.speed {
                        maxspeeds.append(entry.unit == "mph" ? speed * 1.60934 : speed)
                    } else { maxspeeds.append(nil) }
                }
                congestion += leg.annotation?.congestion ?? []
                for step in leg.steps {
                    let loc = CLLocationCoordinate2D(latitude: step.maneuver.location[1],
                                                     longitude: step.maneuver.location[0])
                    let index = nearestIndex(of: loc, in: coordinates)
                    var junction = JunctionInfo()
                    var lanes: [LaneInfo] = []
                    if let first = step.intersections?.first {
                        lanes = (first.lanes ?? []).map {
                            LaneInfo(indications: $0.indications ?? [], valid: $0.valid ?? false)
                        }
                    }
                    for intersection in step.intersections ?? [] {
                        junction.trafficSignal = junction.trafficSignal || (intersection.traffic_signal ?? false)
                        junction.stopSign = junction.stopSign || (intersection.stop_sign ?? false)
                        junction.yieldSign = junction.yieldSign || (intersection.yield_sign ?? false)
                        junction.railwayCrossing = junction.railwayCrossing || (intersection.railway_crossing ?? false)
                    }
                    steps.append(RouteStep(
                        instruction: step.maneuver.instruction,
                        streetName: step.name ?? "",
                        distance: step.distance,
                        maneuverType: step.maneuver.type,
                        modifier: step.maneuver.modifier,
                        location: loc, geometryIndex: index,
                        lanes: lanes, junction: junction))
                }
            }
            return RouteOption(coordinates: coordinates, distance: route.distance,
                               duration: route.duration, steps: steps,
                               maxspeeds: maxspeeds, congestion: congestion)
        }
    }

    private func nearestIndex(of coordinate: CLLocationCoordinate2D,
                              in coordinates: [CLLocationCoordinate2D]) -> Int {
        var best = 0
        var bestDistance = Double.greatestFiniteMagnitude
        for (i, c) in coordinates.enumerated() {
            let d = c.distance(to: coordinate)
            if d < bestDistance { bestDistance = d; best = i }
        }
        return best
    }

    /// Verbindingstest voor Instellingen → Info.
    func testConnection() async -> String {
        let start = Date()
        do {
            _ = try await get(url("/search/searchbox/v1/category/grocery",
                                  ["limit": "1", "proximity": "4.4,51.2"]))
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return "Verbonden · reactie in \(ms) ms"
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "Verbinding mislukt."
        }
    }
}
