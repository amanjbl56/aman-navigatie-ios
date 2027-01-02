import SwiftUI
import MapboxMaps
import CoreLocation

/// Native Mapbox-kaart (Maps SDK v11) in SwiftUI.
/// Stijl: Mapbox Standard 3D of Standard Satellite — native gerenderd,
/// dus satelliet werkt echt. Eigen lagen (route, flitsers, verkeerslichten)
/// als GeoJSON-lagen met slot "top", markers als PointAnnotations.
struct MapController: UIViewRepresentable {
    @ObservedObject var model: AppModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> MapView {
        MapboxOptions.accessToken = model.store.token
        let center = model.location.coordinate
            ?? CLLocationCoordinate2D(latitude: 51.2194, longitude: 4.4025) // Antwerpen
        let options = MapInitOptions(
            cameraOptions: CameraOptions(center: center, zoom: 15, bearing: 0, pitch: 45),
            styleURI: model.store.settings.mapMode == .satellite
                ? .standardSatellite : .standard)
        let mapView = MapView(frame: .zero, mapInitOptions: options)
        context.coordinator.attach(mapView)
        return mapView
    }

    func updateUIView(_ mapView: MapView, context: Context) {
        context.coordinator.sync(mapView)
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, AnnotationInteractionDelegate, GestureManagerDelegate {
        private let model: AppModel
        private weak var mapView: MapView?
        private var pointManager: PointAnnotationManager?
        private var styleLoaded = false
        private var lastStyleMode: MapMode?
        private var lastLightPreset: String?
        private var lastMarkers: [MapMarker] = []
        private var lastCameras: [CLLocationCoordinate2D] = []
        private var lastLights: [CLLocationCoordinate2D] = []
        private var lastToken: String = ""
        private var satelliteFellBack = false
        private var lastLanguage: String?
        private var cancelables: Set<AnyCancelable> = []

        nonisolated init(model: AppModel) { self.model = model }

        func attach(_ mapView: MapView) {
            self.mapView = mapView
            lastToken = model.store.token
            lastStyleMode = model.store.settings.mapMode

            mapView.ornaments.options.scaleBar.visibility = .hidden
            mapView.ornaments.options.compass.visibility = .hidden
            mapView.ornaments.options.logo.margins = CGPoint(x: 10, y: 10)
            mapView.ornaments.options.attributionButton.margins = CGPoint(x: 10, y: 10)

            mapView.location.options.puckType = .puck2D(Puck2DConfiguration(
                topImage: MarkerImage.puckDot(),
                bearingImage: MarkerImage.puckCone(),
                showsAccuracyRing: true))
            mapView.location.options.puckBearingEnabled = true
            // .heading (niet .course): kegel ook zichtbaar bij stilstand.
            mapView.location.options.puckBearing = .heading

            mapView.gestures.delegate = self
            mapView.gestures.options.pitchEnabled = true
            mapView.gestures.options.rotateEnabled = true

            pointManager = mapView.annotations.makePointAnnotationManager()
            pointManager?.delegate = self

            // Lang indrukken = pin plaatsen.
            let longPress = UILongPressGestureRecognizer(
                target: self, action: #selector(handleLongPress(_:)))
            longPress.minimumPressDuration = 0.55
            mapView.addGestureRecognizer(longPress)

            mapView.mapboxMap?.onStyleLoaded.observe { [weak self] _ in
                Task { @MainActor in self?.styleDidLoad() }
            }.store(in: &cancelables)
            mapView.mapboxMap?.onMapLoadingError.observe { [weak self] event in
                Task { @MainActor in
                    self?.model.lastMapError = "\(event.type): \(event.message)"
                    if self?.model.store.settings.mapMode == .satellite {
                        self?.model.satelliteStatus = "Fout: \(event.message)"
                        if event.message.contains("429") {
                            self?.handleSatelliteRateLimit()
                        }
                    }
                }
            }.store(in: &cancelables)
            mapView.mapboxMap?.onCameraChanged.observe { [weak self] event in
                Task { @MainActor in
                    self?.model.mapBearing = event.cameraState.bearing
                }
            }.store(in: &cancelables)

            model.mapCommand = { [weak self] command in self?.handle(command) }
        }

        // MARK: Stijl

        private func styleDidLoad() {
            guard let mapView else { return }
            styleLoaded = true
            // Config precies ÉÉN keer na stijlladen zetten. Elke config-
            // wijziging herlaadt tegels; meerdere calls achter elkaar
            // veroorzaakten HTTP 429 (te veel aanvragen) bij satelliet.
            let preset = model.store.settings.mapMode == .satellite
                ? "day" : model.store.settings.light.preset
            lastLightPreset = preset
            lastLanguage = model.store.language
            try? mapView.mapboxMap?.setStyleImportConfigProperties(
                for: "basemap",
                configs: ["lightPreset": preset, "theme": "default",
                          "show3dObjects": true,
                          "language": model.store.language])
            addCustomLayers(to: mapView)
            lastMarkers = []
            lastCameras = []
            lastLights = []
            syncMarkers(mapView)
            syncSafetyLayers(mapView)
            if model.store.settings.mapMode == .satellite {
                model.satelliteStatus = "Werkt (Standard Satellite, native SDK)"
            }
            // Route opnieuw tekenen na stijlwissel.
            if model.navigating, let route = model.activeRoute {
                drawRoutes([route], selected: 0, overview: false)
            } else if !model.routeOptions.isEmpty {
                drawRoutes(model.routeOptions, selected: model.selectedRouteIndex, overview: true)
            }
        }

        private func applyLightPreset() {
            guard let mapView, styleLoaded else { return }
            // Satelliet: altijd dagbeeld, ongeacht lichtstand.
            let preset = model.store.settings.mapMode == .satellite
                ? "day" : model.store.settings.light.preset
            guard preset != lastLightPreset else { return }
            lastLightPreset = preset
            try? mapView.mapboxMap?.setStyleImportConfigProperty(
                for: "basemap", config: "lightPreset", value: preset)
        }

        private func addCustomLayers(to mapView: MapView) {
            guard let map = mapView.mapboxMap else { return }
            // Iconen voor flitsers/verkeerslichten.
            if let camera = MarkerImage.camera() {
                try? map.addImage(camera, id: "aman-camera")
            }
            if let light = MarkerImage.trafficLight() {
                try? map.addImage(light, id: "aman-traffic-light")
            }
            // Route-bron + lagen.
            if !map.sourceExists(withId: "aman-route") {
                var source = GeoJSONSource(id: "aman-route")
                source.data = .featureCollection(FeatureCollection(features: []))
                try? map.addSource(source)
                var casing = LineLayer(id: "aman-route-casing", source: "aman-route")
                casing.slot = .top
                casing.lineColor = .constant(StyleColor(.white))
                casing.lineWidth = .expression(Exp(.interpolate) {
                    Exp(.linear); Exp(.zoom); 10; 7; 16; 13; 19; 18
                })
                casing.lineCap = .constant(.round)
                casing.lineJoin = .constant(.round)
                try? map.addLayer(casing)
                var line = LineLayer(id: "aman-route-line", source: "aman-route")
                line.slot = .top
                line.lineColor = .expression(Exp(.get) { "color" })
                line.lineWidth = .expression(Exp(.interpolate) {
                    Exp(.linear); Exp(.zoom); 10; 5; 16; 10; 19; 14
                })
                line.lineCap = .constant(.round)
                line.lineJoin = .constant(.round)
                line.lineOpacity = .expression(Exp(.get) { "opacity" })
                try? map.addLayer(line)
            }
            // Veiligheidsbronnen.
            for (sourceId, layerId, image) in [
                ("aman-cameras", "aman-cameras-layer", "aman-camera"),
                ("aman-lights", "aman-lights-layer", "aman-traffic-light"),
            ] where !map.sourceExists(withId: sourceId) {
                var source = GeoJSONSource(id: sourceId)
                source.data = .featureCollection(FeatureCollection(features: []))
                try? map.addSource(source)
                var layer = SymbolLayer(id: layerId, source: sourceId)
                layer.slot = .top
                layer.iconImage = .constant(.name(image))
                layer.iconSize = .expression(Exp(.interpolate) {
                    Exp(.linear); Exp(.zoom); 12; 0.35; 16; 0.55; 19; 0.7
                })
                layer.iconAllowOverlap = .constant(true)
                layer.minZoom = layerId.contains("lights") ? 13.5 : 11
                try? map.addLayer(layer)
            }
        }

        /// Satelliettegels kregen HTTP 429: niet blijven hameren met nieuwe
        /// stijlen, maar eerlijk melden en terug naar 3D (nooit grijze kaart).
        private func handleSatelliteRateLimit() {
            guard !satelliteFellBack else { return }
            satelliteFellBack = true
            model.showToast("Satelliet tijdelijk niet beschikbaar (te veel aanvragen). "
                            + "Terug naar 3D; probeer het zo opnieuw.")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.model.store.settings.mapMode == .satellite else { return }
                self.model.store.settings.mapMode = .standard3D
            }
        }

        // MARK: Sync vanuit SwiftUI

        func sync(_ mapView: MapView) {
            // Token gewijzigd → SDK opnieuw instellen en stijl herladen.
            if model.store.token != lastToken {
                lastToken = model.store.token
                MapboxOptions.accessToken = model.store.token
                styleLoaded = false
                mapView.mapboxMap?.loadStyle(currentStyleURI())
            }
            // Kaartmodus gewijzigd.
            if model.store.settings.mapMode != lastStyleMode {
                lastStyleMode = model.store.settings.mapMode
                styleLoaded = false
                lastLightPreset = nil
                satelliteFellBack = false
                mapView.mapboxMap?.loadStyle(currentStyleURI())
            }
            applyLightPreset()
            if styleLoaded, model.store.language != lastLanguage {
                lastLanguage = model.store.language
                try? mapView.mapboxMap?.setStyleImportConfigProperty(
                    for: "basemap", config: "language", value: model.store.language)
            }
            syncMarkers(mapView)
            syncSafetyLayers(mapView)
            followCamera(mapView)
        }

        private func currentStyleURI() -> StyleURI {
            model.store.settings.mapMode == .satellite
                ? .standardSatellite : .standard
        }

        private func syncMarkers(_ mapView: MapView) {
            guard model.markers != lastMarkers, let pointManager else { return }
            lastMarkers = model.markers
            pointManager.annotations = model.markers.compactMap { marker in
                guard let image = MarkerImage.badge(symbol: marker.symbol,
                                                    color: UIColor(marker.color),
                                                    initial: marker.initial) else { return nil }
                var annotation = PointAnnotation(id: marker.id, coordinate: marker.place.coordinate)
                annotation.image = .init(image: image, name: "marker-\(marker.id)")
                annotation.iconAnchor = .bottom
                annotation.customData = ["placeId": .string(marker.place.id)]
                return annotation
            }
        }

        private func syncSafetyLayers(_ mapView: MapView) {
            guard styleLoaded else { return }
            if model.cameras != lastCameras {
                lastCameras = model.cameras
                updatePoints(source: "aman-cameras", coordinates: model.cameras)
            }
            if model.trafficLights != lastLights {
                lastLights = model.trafficLights
                updatePoints(source: "aman-lights", coordinates: model.trafficLights)
            }
        }

        private func updatePoints(source: String, coordinates: [CLLocationCoordinate2D]) {
            guard let mapView, let map = mapView.mapboxMap, map.sourceExists(withId: source) else { return }
            let features = coordinates.map { Feature(geometry: .point(Point($0))) }
            map.updateGeoJSONSource(
                withId: source, geoJSON: .featureCollection(FeatureCollection(features: features)))
        }

        // MARK: Camera volgen

        private var lastFollowCenter: CLLocationCoordinate2D?
        private var lastFollowBearing: Double = -999
        private func followCamera(_ mapView: MapView) {
            guard model.following, model.navigating || model.freeDriving,
                  let coordinate = model.location.coordinate else { return }
            let headingUp = model.store.settings.orientation == .heading
            let bearing = headingUp && model.location.course >= 0
                ? model.location.course : (headingUp ? model.location.heading : 0)
            // Niet bij elke SwiftUI-update opnieuw animeren (schokkerig).
            if let last = lastFollowCenter,
               last.distance(to: coordinate) < 4,
               abs(bearing - lastFollowBearing) < 2 { return }
            lastFollowCenter = coordinate
            lastFollowBearing = bearing
            let camera = CameraOptions(
                center: coordinate,
                padding: UIEdgeInsets(top: 180, left: 0, bottom: 220, right: 0),
                zoom: model.location.speedKmh > 80 ? 15.5 : 17,
                bearing: bearing >= 0 ? bearing : 0,
                pitch: 55)
            mapView.camera.ease(to: camera, duration: 0.9)
        }

        // MARK: Opdrachten

        private func handle(_ command: MapCommand) {
            guard let mapView else { return }
            switch command {
            case .showRoutes(let options, let selected):
                drawRoutes(options, selected: selected, overview: true)
            case .clearRoutes:
                updateRouteFeatures([])
            case .startNavigation(let route):
                drawRoutes([route], selected: 0, overview: false)
                model.following = true
                followCamera(mapView)
            case .stopNavigation:
                updateRouteFeatures([])
            case .freeDrive:
                model.following = true
                followCamera(mapView)
            case .centerOnUser:
                model.following = true
                if model.navigating || model.freeDriving {
                    followCamera(mapView)
                } else if let coordinate = model.location.coordinate {
                    mapView.camera.ease(
                        to: CameraOptions(center: coordinate, zoom: 16, bearing: 0, pitch: 45),
                        duration: 0.8)
                }
            case .overview:
                if let route = model.activeRoute {
                    model.following = false
                    fit(coordinates: route.coordinates)
                }
            case .fitMarkers(let coordinates):
                var all = coordinates
                if let user = model.location.coordinate { all.append(user) }
                if all.count > 1 { fit(coordinates: all) }
                else if let only = all.first {
                    mapView.camera.ease(
                        to: CameraOptions(center: only, zoom: 14, bearing: 0, pitch: 0),
                        duration: 0.8)
                }
            }
        }

        private func drawRoutes(_ options: [RouteOption], selected: Int, overview: Bool) {
            var features: [Feature] = []
            for (index, route) in options.enumerated() {
                let isSelected = index == selected
                if isSelected && !route.congestion.isEmpty {
                    // Verkeerskleuren per segment.
                    var segmentStart = 0
                    var currentColor = congestionColor(route.congestion.first ?? nil)
                    for i in 1..<route.coordinates.count {
                        let color = congestionColor(
                            i - 1 < route.congestion.count ? route.congestion[i - 1] : nil)
                        if color != currentColor || i == route.coordinates.count - 1 {
                            let slice = Array(route.coordinates[segmentStart...i])
                            if slice.count > 1 {
                                features.append(routeFeature(slice, color: currentColor, opacity: 1))
                            }
                            segmentStart = i
                            currentColor = color
                        }
                    }
                } else {
                    features.append(routeFeature(
                        route.coordinates,
                        color: isSelected ? "#007AFF" : "#8E8E93",
                        opacity: isSelected ? 1 : 0.55))
                }
            }
            updateRouteFeatures(features)
            if overview, let route = options.indices.contains(selected) ? options[selected] : options.first {
                fit(coordinates: route.coordinates)
            }
        }

        private func routeFeature(_ coordinates: [CLLocationCoordinate2D],
                                  color: String, opacity: Double) -> Feature {
            var feature = Feature(geometry: .lineString(LineString(coordinates)))
            feature.properties = ["color": .string(color), "opacity": .number(opacity)]
            return feature
        }

        private func congestionColor(_ congestion: String?) -> String {
            switch congestion {
            case "low": return "#34C759"
            case "moderate": return "#FFCC00"
            case "heavy": return "#FF9500"
            case "severe": return "#FF3B30"
            default: return "#007AFF"
            }
        }

        private func updateRouteFeatures(_ features: [Feature]) {
            guard let mapView, styleLoaded, let map = mapView.mapboxMap,
                  map.sourceExists(withId: "aman-route") else { return }
            map.updateGeoJSONSource(
                withId: "aman-route",
                geoJSON: .featureCollection(FeatureCollection(features: features)))
        }

        private func fit(coordinates: [CLLocationCoordinate2D]) {
            guard let mapView, let map = mapView.mapboxMap, coordinates.count > 1 else { return }
            let camera = map.camera(
                for: coordinates,
                padding: UIEdgeInsets(top: 90, left: 50, bottom: 340, right: 50),
                bearing: 0, pitch: 0)
            mapView.camera.ease(to: camera, duration: 0.9)
        }

        // MARK: Interactie

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let mapView, let map = mapView.mapboxMap else { return }
            let point = gesture.location(in: mapView)
            let coordinate = map.coordinate(for: point)
            model.haptic(.medium)
            model.pinPlace = Place(name: "Gemarkeerde plaats", address: "",
                                   latitude: coordinate.latitude,
                                   longitude: coordinate.longitude)
            model.selectedPlace = model.pinPlace
        }

        nonisolated func annotationManager(_ manager: AnnotationManager,
                               didDetectTappedAnnotations annotations: [Annotation]) {
            MainActor.assumeIsolated {
                guard let annotation = annotations.first as? PointAnnotation,
                      case .string(let placeId)? = annotation.customData["placeId"],
                      let marker = model.markers.first(where: { $0.place.id == placeId }) else { return }
                model.haptic()
                model.selectedPlace = marker.place
            }
        }

        nonisolated func gestureManager(_ gestureManager: GestureManager, didBegin gestureType: GestureType) {
            MainActor.assumeIsolated {
                if gestureType == .pan || gestureType == .pinch || gestureType == .rotation {
                    if model.navigating || model.freeDriving {
                        model.following = false
                    }
                }
            }
        }

        nonisolated func gestureManager(_ gestureManager: GestureManager, didEnd gestureType: GestureType, willAnimate: Bool) {}

        nonisolated func gestureManager(_ gestureManager: GestureManager, didEndAnimatingFor gestureType: GestureType) {}
    }
}

// MARK: - Marker-iconen tekenen

enum MarkerImage {
    private static var cache: [String: UIImage] = [:]

    static func badge(symbol: String, color: UIColor, initial: String?) -> UIImage? {
        let key = "\(symbol)|\(color)|\(initial ?? "")"
        if let cached = cache[key] { return cached }
        // Apple Maps-formaat (~34pt), geen reuzenpins.
        let size = CGSize(width: 34, height: 42)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { context in
            context.cgContext.scaleBy(x: 34.0 / 72.0, y: 42.0 / 88.0)
            let circle = CGRect(x: 6, y: 2, width: 60, height: 60)
            context.cgContext.setShadow(offset: CGSize(width: 0, height: 3),
                                        blur: 6, color: UIColor.black.withAlphaComponent(0.3).cgColor)
            color.setFill()
            UIBezierPath(ovalIn: circle).fill()
            context.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
            // Punt onderaan.
            let tip = UIBezierPath()
            tip.move(to: CGPoint(x: 26, y: 56))
            tip.addLine(to: CGPoint(x: 36, y: 84))
            tip.addLine(to: CGPoint(x: 46, y: 56))
            tip.close()
            color.setFill()
            tip.fill()
            UIColor.white.setStroke()
            let ring = UIBezierPath(ovalIn: circle.insetBy(dx: 2, dy: 2))
            ring.lineWidth = 4
            ring.stroke()
            if let initial {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 30, weight: .bold),
                    .foregroundColor: UIColor.white,
                ]
                let text = initial as NSString
                let textSize = text.size(withAttributes: attributes)
                text.draw(at: CGPoint(x: 36 - textSize.width / 2, y: 32 - textSize.height / 2),
                          withAttributes: attributes)
            } else if let icon = UIImage(systemName: symbol,
                                         withConfiguration: UIImage.SymbolConfiguration(
                                            pointSize: 26, weight: .semibold)) {
                let tinted = icon.withTintColor(.white, renderingMode: .alwaysOriginal)
                tinted.draw(in: CGRect(x: 36 - tinted.size.width / 2,
                                       y: 32 - tinted.size.height / 2,
                                       width: tinted.size.width, height: tinted.size.height))
            }
        }
        cache[key] = image
        return image
    }

    static func puckDot() -> UIImage {
        let size = CGSize(width: 44, height: 44)
        return UIGraphicsImageRenderer(size: size).image { context in
            context.cgContext.setShadow(offset: CGSize(width: 0, height: 2),
                                        blur: 4, color: UIColor.black.withAlphaComponent(0.35).cgColor)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: 7, y: 7, width: 30, height: 30)).fill()
            context.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
            UIColor.systemBlue.setFill()
            UIBezierPath(ovalIn: CGRect(x: 12, y: 12, width: 20, height: 20)).fill()
        }
    }

    static func puckCone() -> UIImage {
        // Richtingskegel boven de stip (wijst naar boven = heading).
        let size = CGSize(width: 76, height: 76)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let cone = UIBezierPath()
            cone.move(to: CGPoint(x: 38, y: 38))
            cone.addLine(to: CGPoint(x: 24, y: 4))
            cone.addQuadCurve(to: CGPoint(x: 52, y: 4),
                              controlPoint: CGPoint(x: 38, y: -4))
            cone.close()
            UIColor.systemBlue.withAlphaComponent(0.35).setFill()
            cone.fill()
        }
    }

    static func camera() -> UIImage? {
        let size = CGSize(width: 64, height: 64)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemRed.setFill()
            UIBezierPath(ovalIn: CGRect(x: 4, y: 4, width: 56, height: 56)).fill()
            UIColor.white.setStroke()
            let ring = UIBezierPath(ovalIn: CGRect(x: 6, y: 6, width: 52, height: 52))
            ring.lineWidth = 4
            ring.stroke()
            if let icon = UIImage(systemName: "camera.fill",
                                  withConfiguration: UIImage.SymbolConfiguration(
                                    pointSize: 24, weight: .bold)) {
                let tinted = icon.withTintColor(.white, renderingMode: .alwaysOriginal)
                tinted.draw(in: CGRect(x: 32 - tinted.size.width / 2,
                                       y: 32 - tinted.size.height / 2,
                                       width: tinted.size.width, height: tinted.size.height))
            }
            _ = context
        }
    }

    static func trafficLight() -> UIImage? {
        let size = CGSize(width: 40, height: 72)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor(white: 0.15, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 4, y: 2, width: 32, height: 68),
                         cornerRadius: 9).fill()
            let colors: [UIColor] = [.systemRed, .systemOrange, .systemGreen]
            for (index, color) in colors.enumerated() {
                color.withAlphaComponent(index == 1 ? 1 : 0.35).setFill()
                UIBezierPath(ovalIn: CGRect(x: 13, y: 8 + CGFloat(index) * 21,
                                            width: 14, height: 14)).fill()
            }
        }
    }
}
