import Foundation
import CoreLocation
import Combine
import UIKit

/// Centrale app-staat + navigatielogica. Alle schermen lezen hieruit;
/// de kaart (MapController) krijgt opdrachten via callbacks.
@MainActor
final class AppModel: ObservableObject {
    @Published var store = AppStore()
    let api = MapboxAPI()
    let osm = OSMService()
    let weatherService = WeatherService()
    let speech = SpeechService()
    let location = LocationService()
    let network = NetworkMonitor()

    // Kaart / UI
    @Published var markers: [MapMarker] = []
    @Published var chargerPlaces: [Place] = []
    @Published var chargerSort: ChargerSort = .nearest
    @Published var showChargerList = false
    @Published var activeCategories: Set<String> = []
    @Published var selectedPlace: Place?
    @Published var pinPlace: Place?
    @Published var toast: String?
    @Published var weather: WeatherInfo?
    @Published var following = true
    @Published var mapBearing: Double = 0
    @Published var searchActive = false
    @Published var showSettings = false
    @Published var showBrands = false
    @Published var satelliteStatus = "Niet getest"
    @Published var lastMapError: String?
    @Published var connectionTestResult: String?

    // Routeplanning
    @Published var routeOptions: [RouteOption] = []
    @Published var selectedRouteIndex = 0
    @Published var routeDestination: Place?
    @Published var planningRoute = false

    // Navigatie
    @Published var navigating = false
    @Published var freeDriving = false
    @Published var activeRoute: RouteOption?
    @Published var currentStepIndex = 0
    @Published var distanceToManeuver: Double = 0
    @Published var remainingDistance: Double = 0
    @Published var remainingDuration: Double = 0
    @Published var currentStreet = ""
    @Published var speedLimit: Double?
    @Published var speedLimitSource = "onbekend"
    @Published var junctionWarning: String?
    @Published var arrived = false
    @Published var arrivedName = ""
    @Published var routeUpdatedAt: Date?

    // Flitsers / verkeerslichten
    @Published var cameras: [CLLocationCoordinate2D] = []
    @Published var trafficLights: [CLLocationCoordinate2D] = []

    /// Opdrachten aan de kaartlaag (ingesteld door MapController).
    var mapCommand: ((MapCommand) -> Void)?

    private var progressIndex = 0
    private var spokenStepKeys: Set<String> = []
    private var navigationStartedAt: Date?
    private var lastFasterCheck: Date?
    private var lastCameraWarning: Date?
    private var lastSpeedWarning: Date?
    private var breakWarned = false
    private var toastTask: Task<Void, Never>?
    private var categoryCache: [String: (places: [Place], date: Date, center: CLLocationCoordinate2D)] = [:]
    private var brandCache: [String: (places: [Place], date: Date, center: CLLocationCoordinate2D)] = [:]

    init() {
        api.token = store.token
        api.language = store.language
        speech.enabled = store.settings.voice
        speech.languageCode = store.language
        location.onUpdate = { [weak self] loc in self?.handleLocation(loc) }
        if let last = store.lastPosition { location.coordinate = last }
    }

    func setLanguage(_ code: String) {
        store.language = code
        api.language = code
        speech.languageCode = code
    }

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { toast = nil }
        }
    }

    func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    // MARK: Locatie

    private func handleLocation(_ loc: CLLocation) {
        store.rememberPosition(loc.coordinate)
        if navigating { updateNavigation(loc) }
        else { refreshSpeedLimit(at: loc.coordinate) }
        checkSpeedWarning()
    }

    private func checkSpeedWarning() {
        guard store.settings.speedWarn, let limit = speedLimit,
              location.speedKmh > limit + 7 else { return }
        if let last = lastSpeedWarning, Date().timeIntervalSince(last) < 30 { return }
        lastSpeedWarning = Date()
        speech.speak("Let op, je rijdt te hard. De limiet is \(Int(limit)) kilometer per uur.",
                     key: "speed", minInterval: 30)
    }

    func refreshSpeedLimit(at coordinate: CLLocationCoordinate2D, force: Bool = false) {
        Task {
            let limit = await osm.currentSpeedLimit(at: coordinate, force: force)
            if !navigating || speedLimit == nil {
                speedLimit = limit
                speedLimitSource = limit.map { "OpenStreetMap (\(Int($0)))" }
                    ?? "onbekend op deze weg"
            }
        }
    }

    func loadWeather() {
        guard let coordinate = location.coordinate else { return }
        Task { weather = await weatherService.weather(at: coordinate) }
    }

    // MARK: Categorieën en merken (alleen markers, aan/uit)

    func toggleCategory(_ def: CategoryDef) {
        haptic()
        if activeCategories.contains(def.id) {
            activeCategories.remove(def.id)
            markers.removeAll { $0.kind == def.id }
            if def.id == "charging_station" { chargerPlaces = [] }
            return
        }
        guard let near = location.coordinate else {
            showToast("Nog geen locatie. Wacht even op GPS.")
            return
        }
        activeCategories.insert(def.id)
        Task {
            do {
                let places: [Place]
                if def.id == "charging_station" {
                    // Laadpalen uit OSM: met kW/stekkers/operator-info.
                    places = await osm.chargers(near: near)
                    if places.isEmpty { throw APIError.noResults }
                    chargerPlaces = places
                } else if let cached = categoryCache[def.id],
                   cached.center.distance(to: near) < 1000,
                   Date().timeIntervalSince(cached.date) < 300 {
                    places = cached.places
                } else {
                    places = try await api.categoryPlaces(def, near: near)
                    categoryCache[def.id] = (places, Date(), near)
                }
                markers.removeAll { $0.kind == def.id }
                markers += places.map {
                    MapMarker(place: $0, kind: def.id, symbol: def.symbol, color: def.color)
                }
                if places.isEmpty { showToast("Geen \(def.label.lowercased()) gevonden in de buurt.") }
                else { mapCommand?(.fitMarkers(places.map(\.coordinate))) }
            } catch {
                activeCategories.remove(def.id)
                showToast((error as? LocalizedError)?.errorDescription
                          ?? "Geen \(def.label.lowercased()) gevonden in de buurt.")
            }
        }
    }

    var sortedChargers: [Place] {
        switch chargerSort {
        case .nearest:
            return chargerPlaces.sorted {
                ($0.distance(from: location.coordinate) ?? .infinity)
                    < ($1.distance(from: location.coordinate) ?? .infinity)
            }
        case .fastest:
            return chargerPlaces.sorted { ($0.powerKW ?? -1) > ($1.powerKW ?? -1) }
        case .mostPlaces:
            return chargerPlaces.sorted { ($0.capacity ?? -1) > ($1.capacity ?? -1) }
        case .cheapest:
            return chargerPlaces.sorted {
                ($0.pricePerKWh ?? .infinity) < ($1.pricePerKWh ?? .infinity)
            }
        }
    }

    func toggleBrand(_ brand: BrandDef) {
        haptic()
        let kind = "brand:\(brand.name)"
        if store.activeBrands.contains(brand.name) {
            store.activeBrands.remove(brand.name)
            markers.removeAll { $0.kind == kind }
            return
        }
        guard let near = location.coordinate else {
            showToast("Nog geen locatie. Wacht even op GPS.")
            return
        }
        store.activeBrands.insert(brand.name)
        Task {
            let places: [Place]
            if let cached = brandCache[brand.name],
               cached.center.distance(to: near) < 1000,
               Date().timeIntervalSince(cached.date) < 600 {
                places = cached.places
            } else {
                places = (try? await api.brandPlaces(brand, near: near)) ?? []
                brandCache[brand.name] = (places, Date(), near)
            }
            markers.removeAll { $0.kind == kind }
            markers += places.map {
                MapMarker(place: $0, kind: kind, symbol: "storefront.fill",
                          color: brand.color, initial: brand.initial)
            }
            if places.isEmpty { showToast("Geen \(brand.name) gevonden in de buurt.") }
            else { mapCommand?(.fitMarkers(places.map(\.coordinate))) }
        }
    }

    func clearBrands() {
        store.activeBrands = []
        markers.removeAll { $0.kind.hasPrefix("brand:") }
    }

    func restoreBrands() {
        for name in store.activeBrands {
            if let brand = Brands.all.first(where: { $0.name == name }) {
                store.activeBrands.remove(name)
                toggleBrand(brand)
            }
        }
    }

    // MARK: Routeplanning

    func planRoute(to destination: Place) {
        guard let from = location.coordinate else {
            showToast("Nog geen locatie. Wacht even op GPS.")
            return
        }
        routeDestination = destination
        planningRoute = true
        routeOptions = []
        Task {
            do {
                var options = try await api.routes(from: from, to: destination.coordinate,
                                                   settings: store.settings)
                labelRoutes(&options)
                if !store.settings.avoidMotorway,
                   let noMotorway = try? await api.routesAvoidingMotorway(
                        from: from, to: destination.coordinate).first,
                   let fastest = options.first,
                   abs(noMotorway.distance - fastest.distance) > 800
                    || abs(noMotorway.duration - fastest.duration) > 240 {
                    var extra = noMotorway
                    extra.label = "Zonder snelweg"
                    options.append(extra)
                }
                routeOptions = options
                selectedRouteIndex = 0
                mapCommand?(.showRoutes(options, selected: 0))
            } catch {
                showToast((error as? LocalizedError)?.errorDescription ?? "Route berekenen mislukt.")
                routeDestination = nil
                mapCommand?(.clearRoutes)
            }
            planningRoute = false
        }
    }

    private func labelRoutes(_ options: inout [RouteOption]) {
        guard !options.isEmpty else { return }
        let fastest = options.indices.min { options[$0].duration < options[$1].duration }!
        let shortest = options.indices.min { options[$0].distance < options[$1].distance }!
        for i in options.indices {
            if i == fastest && i == shortest { options[i].label = "Snelste en kortste route" }
            else if i == fastest { options[i].label = "Snelste route" }
            else if i == shortest { options[i].label = "Kortste route · zuinigste" }
            else { options[i].label = "Alternatieve route" }
        }
        options.sort { $0.duration < $1.duration }
    }

    func selectRoute(_ index: Int) {
        guard routeOptions.indices.contains(index) else { return }
        selectedRouteIndex = index
        haptic()
        mapCommand?(.showRoutes(routeOptions, selected: index))
    }

    func cancelPlanning() {
        routeOptions = []
        routeDestination = nil
        mapCommand?(.clearRoutes)
    }

    // MARK: Navigatie

    func startNavigation() {
        guard routeOptions.indices.contains(selectedRouteIndex),
              let destination = routeDestination else { return }
        let route = routeOptions[selectedRouteIndex]
        activeRoute = route
        navigating = true
        freeDriving = false
        arrived = false
        following = true
        progressIndex = 0
        currentStepIndex = 0
        spokenStepKeys = []
        navigationStartedAt = Date()
        lastFasterCheck = Date()
        breakWarned = false
        routeUpdatedAt = Date()
        store.addRecent(destination)
        UIApplication.shared.isIdleTimerDisabled = true
        mapCommand?(.startNavigation(route))
        loadCamerasAlongRoute(route)
        if let coordinate = location.coordinate {
            refreshSpeedLimit(at: coordinate, force: true)
        }
        if let first = route.steps.first {
            speech.speak(first.instruction)
        }
        routeOptions = []
        routeDestination = destination
    }

    func stopNavigation() {
        navigating = false
        freeDriving = false
        activeRoute = nil
        routeOptions = []
        routeDestination = nil
        junctionWarning = nil
        UIApplication.shared.isIdleTimerDisabled = false
        speech.stop()
        mapCommand?(.stopNavigation)
    }

    func startFreeDrive() {
        freeDriving = true
        following = true
        UIApplication.shared.isIdleTimerDisabled = true
        if let coordinate = location.coordinate {
            refreshSpeedLimit(at: coordinate, force: true)
            loadCamerasAround(coordinate)
        }
        mapCommand?(.freeDrive)
    }

    private func loadCamerasAlongRoute(_ route: RouteOption) {
        guard store.settings.cameras || store.settings.trafficLights else { return }
        let lats = route.coordinates.map(\.latitude)
        let lngs = route.coordinates.map(\.longitude)
        guard let south = lats.min(), let north = lats.max(),
              let west = lngs.min(), let east = lngs.max() else { return }
        let pad = 0.01
        Task {
            let result = await osm.camerasAndLights(
                south: south - pad, west: west - pad, north: north + pad, east: east + pad)
            cameras = store.settings.cameras ? result.cameras : []
            trafficLights = store.settings.trafficLights ? result.lights : []
        }
    }

    private func loadCamerasAround(_ coordinate: CLLocationCoordinate2D) {
        let pad = 0.03
        Task {
            let result = await osm.camerasAndLights(
                south: coordinate.latitude - pad, west: coordinate.longitude - pad,
                north: coordinate.latitude + pad, east: coordinate.longitude + pad)
            cameras = store.settings.cameras ? result.cameras : []
            trafficLights = store.settings.trafficLights ? result.lights : []
        }
    }

    private func updateNavigation(_ loc: CLLocation) {
        guard let route = activeRoute, route.coordinates.count > 1 else { return }
        let coordinate = loc.coordinate

        // Voortgang langs de route (venster rond vorige index).
        var bestIndex = progressIndex
        var bestDistance = Double.greatestFiniteMagnitude
        let start = max(0, progressIndex - 5)
        let end = min(route.coordinates.count - 1, progressIndex + 120)
        for i in start...end {
            let d = route.coordinates[i].distance(to: coordinate)
            if d < bestDistance { bestDistance = d; bestIndex = i }
        }
        if bestDistance > 80 {
            // Volledige scan als terugval, anders herberekenen.
            for i in route.coordinates.indices {
                let d = route.coordinates[i].distance(to: coordinate)
                if d < bestDistance { bestDistance = d; bestIndex = i }
            }
        }
        progressIndex = bestIndex

        // Resterende afstand/tijd.
        var remaining = 0.0
        if bestIndex < route.coordinates.count - 1 {
            for i in bestIndex..<(route.coordinates.count - 1) {
                remaining += route.coordinates[i].distance(to: route.coordinates[i + 1])
            }
        }
        remainingDistance = remaining
        let fraction = route.distance > 0 ? min(1, remaining / route.distance) : 0
        remainingDuration = route.duration * fraction

        // Huidige stap.
        let steps = route.steps
        var stepIndex = steps.lastIndex { $0.geometryIndex <= bestIndex } ?? 0
        if stepIndex + 1 < steps.count {
            let next = steps[stepIndex + 1]
            distanceToManeuver = coordinate.distance(to: next.location)
            if distanceToManeuver < 25 { stepIndex += 1 }
        }
        currentStepIndex = min(stepIndex, max(0, steps.count - 1))
        if steps.indices.contains(currentStepIndex) {
            currentStreet = steps[currentStepIndex].streetName
        }
        let nextIndex = currentStepIndex + 1
        if steps.indices.contains(nextIndex) {
            distanceToManeuver = coordinate.distance(to: steps[nextIndex].location)
            announceStep(steps[nextIndex], index: nextIndex)
            junctionWarning = junctionText(steps[nextIndex])
        } else {
            distanceToManeuver = remaining
            junctionWarning = nil
        }

        // Snelheidslimiet: route-annotatie, nabije segmenten, dan OSM.
        updateSpeedLimit(route: route, segment: bestIndex, coordinate: coordinate)

        // Flitserwaarschuwing.
        checkCameraWarning(coordinate)

        // Pauzeherinnering na 2 uur.
        if store.settings.breakReminder, !breakWarned,
           let started = navigationStartedAt, Date().timeIntervalSince(started) > 7200 {
            breakWarned = true
            speech.speak("Je rijdt al twee uur. Neem even pauze als dat kan.")
            showToast("Pauzeherinnering: je rijdt al 2 uur.")
        }

        // Aankomst.
        if remaining < 40 || (routeDestination.map { coordinate.distance(to: $0.coordinate) < 40 } ?? false) {
            arrivedName = routeDestination?.name ?? ""
            arrived = true
            speech.speak("Je bent aangekomen.")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            stopNavigation()
            return
        }

        // Van route af → herberekenen.
        if bestDistance > 70 {
            reroute(from: coordinate)
            return
        }

        // Snellere route controleren (elke 3 minuten).
        if store.settings.autoFasterRoute,
           let last = lastFasterCheck, Date().timeIntervalSince(last) > 180 {
            lastFasterCheck = Date()
            checkFasterRoute(from: coordinate)
        }
    }

    private func announceStep(_ step: RouteStep, index: Int) {
        let thresholds: [(Double, String)] = [
            (800, "far"), (300, "mid"), (80, "near"),
        ]
        for (distance, key) in thresholds where distanceToManeuver <= distance {
            let spokenKey = "\(index)-\(key)"
            if !spokenStepKeys.contains(spokenKey) {
                spokenStepKeys.insert(spokenKey)
                if key == "near" {
                    speech.speak(step.instruction)
                } else {
                    speech.speak("Over \(Int(distance)) meter: \(step.instruction)")
                }
            }
            break
        }
    }

    private func junctionText(_ step: RouteStep) -> String? {
        guard distanceToManeuver < 400 else { return nil }
        let d = Format.distance(distanceToManeuver, units: store.settings.units)
        if step.junction.trafficSignal { return "Verkeerslicht · \(d)" }
        if step.junction.stopSign { return "Stopbord · \(d)" }
        if step.junction.yieldSign { return "Voorrang verlenen · \(d)" }
        if step.junction.railwayCrossing { return "Spoorwegovergang · \(d)" }
        return nil
    }

    private func updateSpeedLimit(route: RouteOption, segment: Int,
                                  coordinate: CLLocationCoordinate2D) {
        if route.maxspeeds.indices.contains(segment), let limit = route.maxspeeds[segment] {
            speedLimit = limit
            speedLimitSource = "route (\(Int(limit)))"
            return
        }
        // Nabije segmenten, voorkeur vooruit, max ~300 m.
        var travelled = 0.0
        var i = segment
        while i < route.maxspeeds.count && travelled < 300 {
            if let limit = route.maxspeeds[i] {
                speedLimit = limit
                speedLimitSource = "route (\(Int(limit)))"
                return
            }
            if route.coordinates.indices.contains(i + 1) {
                travelled += route.coordinates[i].distance(to: route.coordinates[i + 1])
            }
            i += 1
        }
        refreshSpeedLimit(at: coordinate)
    }

    private func checkCameraWarning(_ coordinate: CLLocationCoordinate2D) {
        guard store.settings.cameras else { return }
        let nearest = cameras.map { $0.distance(to: coordinate) }.min() ?? .infinity
        if nearest < 400 {
            if let last = lastCameraWarning, Date().timeIntervalSince(last) < 60 { return }
            lastCameraWarning = Date()
            speech.speak("Let op, flitser over \(Int(nearest / 10) * 10) meter.",
                         key: "camera", minInterval: 60)
            showToast("Flitser over \(Format.distance(nearest, units: store.settings.units))")
        }
    }

    private var rerouting = false
    private func reroute(from coordinate: CLLocationCoordinate2D) {
        guard !rerouting, let destination = routeDestination else { return }
        rerouting = true
        speech.speak("Route wordt herberekend.")
        Task {
            defer { rerouting = false }
            guard let options = try? await api.routes(
                    from: coordinate, to: destination.coordinate,
                    settings: store.settings, alternatives: false),
                  let route = options.first else { return }
            activeRoute = route
            progressIndex = 0
            currentStepIndex = 0
            spokenStepKeys = []
            routeUpdatedAt = Date()
            mapCommand?(.startNavigation(route))
            loadCamerasAlongRoute(route)
        }
    }

    private func checkFasterRoute(from coordinate: CLLocationCoordinate2D) {
        guard let destination = routeDestination, distanceToManeuver > 200 else { return }
        Task {
            guard let options = try? await api.routes(
                    from: coordinate, to: destination.coordinate,
                    settings: store.settings, alternatives: false),
                  let fresh = options.first else { return }
            if fresh.duration < remainingDuration - 120
                && fresh.duration < remainingDuration * 0.95 {
                activeRoute = fresh
                progressIndex = 0
                currentStepIndex = 0
                spokenStepKeys = []
                routeUpdatedAt = Date()
                mapCommand?(.startNavigation(fresh))
                speech.speak("Snellere route gevonden.")
                showToast("Snellere route toegepast.")
            } else {
                routeUpdatedAt = Date()
            }
        }
    }
}

enum ChargerSort: String, CaseIterable {
    case nearest = "Dichtstbij"
    case fastest = "Snelste (kW)"
    case mostPlaces = "Meeste plaatsen"
    case cheapest = "Goedkoopste"
}

enum MapCommand {
    case showRoutes([RouteOption], selected: Int)
    case clearRoutes
    case startNavigation(RouteOption)
    case stopNavigation
    case freeDrive
    case centerOnUser
    case overview
    case fitMarkers([CLLocationCoordinate2D])
}
