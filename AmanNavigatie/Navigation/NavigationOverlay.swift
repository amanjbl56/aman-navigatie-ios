import SwiftUI

/// Navigatie-overlays zoals Apple Maps: glass banner, snelheid/limiet,
/// straatnaambordje, aankomstkaart, centreer-knop. Niets overlapt.
struct NavigationOverlay: View {
    @ObservedObject var model: AppModel
    @State private var showSettings = false
    @State private var showCategories = false

    var body: some View {
        ZStack {
            VStack(spacing: 10) {
                if model.navigating { banner }
                HStack {
                    Spacer()
                    sideButtons
                }
                Spacer()
                if !model.following {
                    centerButton
                }
                bottomArea
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .sheet(isPresented: $showSettings) { SettingsView(model: model) }
        .confirmationDialog("In de buurt tonen", isPresented: $showCategories,
                            titleVisibility: .visible) {
            ForEach(Categories.all) { def in
                Button((model.activeCategories.contains(def.id) ? "✓ " : "") + def.label) {
                    model.toggleCategory(def)
                }
            }
            Button("Annuleer", role: .cancel) {}
        }
    }

    // MARK: Banner

    private var nextStep: RouteStep? {
        guard let route = model.activeRoute,
              route.steps.indices.contains(model.currentStepIndex + 1) else { return nil }
        return route.steps[model.currentStepIndex + 1]
    }
    private var stepAfterNext: RouteStep? {
        guard let route = model.activeRoute,
              route.steps.indices.contains(model.currentStepIndex + 2) else { return nil }
        return route.steps[model.currentStepIndex + 2]
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: maneuverSymbol(nextStep))
                    .font(.system(size: 44, weight: .bold))
                    .frame(width: 58)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Format.distance(model.distanceToManeuver,
                                         units: model.store.settings.units))
                        .font(.system(size: 34, weight: .bold))
                    Text(nextStep?.instruction ?? "Volg de route")
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            if let lanes = nextStep?.lanes, !lanes.isEmpty, model.distanceToManeuver < 500 {
                laneBar(lanes)
            }
            if let warning = model.junctionWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.orange)
            }
            if let after = stepAfterNext {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: maneuverSymbol(after))
                        .font(.system(size: 17, weight: .bold))
                    Text(after.streetName.isEmpty ? after.instruction : after.streetName)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(cornerRadius: 30)
    }

    private func laneBar(_ lanes: [LaneInfo]) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(lanes.enumerated()), id: \.offset) { _, lane in
                Image(systemName: laneSymbol(lane))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(lane.valid ? Color.accentColor : .secondary.opacity(0.5))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(lane.valid ? Color.accentColor.opacity(0.15)
                                : Color(.secondarySystemFill),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func laneSymbol(_ lane: LaneInfo) -> String {
        let indications = lane.indications.joined(separator: " ")
        if indications.contains("uturn") { return "arrow.uturn.left" }
        if indications.contains("sharp left") || indications.contains("left") {
            return indications.contains("straight") ? "arrow.up.left" : "arrow.turn.up.left"
        }
        if indications.contains("sharp right") || indications.contains("right") {
            return indications.contains("straight") ? "arrow.up.right" : "arrow.turn.up.right"
        }
        return "arrow.up"
    }

    private func maneuverSymbol(_ step: RouteStep?) -> String {
        guard let step else { return "arrow.up" }
        switch step.modifier {
        case "left": return "arrow.turn.up.left"
        case "right": return "arrow.turn.up.right"
        case "sharp left": return "arrow.uturn.left"
        case "sharp right": return "arrow.uturn.right"
        case "slight left": return "arrow.up.left"
        case "slight right": return "arrow.up.right"
        case "uturn": return "arrow.uturn.left"
        default:
            return step.maneuverType == "arrive" ? "flag.checkered" : "arrow.up"
        }
    }

    // MARK: Zijknoppen

    private var sideButtons: some View {
        VStack(spacing: 12) {
            if abs(model.mapBearing) > 2 {
                GlassCircleButton(symbol: "location.north.circle.fill") {
                    model.mapCommand?(.centerOnUser)
                }
            }
            GlassCircleButton(symbol: "square.3.layers.3d",
                              active: model.store.settings.mapMode == .satellite) {
                model.haptic()
                model.store.settings.mapMode =
                    model.store.settings.mapMode == .satellite ? .standard3D : .satellite
            }
            if model.navigating {
                GlassCircleButton(symbol: "map") {
                    model.mapCommand?(.overview)
                }
                GlassCircleButton(
                    symbol: model.store.settings.voice ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    active: model.store.settings.voice) {
                        model.store.settings.voice.toggle()
                        model.speech.enabled = model.store.settings.voice
                    }
                GlassCircleButton(symbol: "bolt.fill") { showCategories = true }
            }
            GlassCircleButton(symbol: "location.fill", active: model.following) {
                model.mapCommand?(.centerOnUser)
            }
        }
    }

    private var centerButton: some View {
        Button {
            model.haptic(.medium)
            model.mapCommand?(.centerOnUser)
        } label: {
            Label("Centreer", systemImage: "location.fill")
                .font(.headline)
                .padding(.horizontal, 20)
                .frame(height: 50)
                .glass(cornerRadius: 25, tint: .blue.opacity(0.25))
        }
        .buttonStyle(.plain)
    }

    // MARK: Onderkant

    private var bottomArea: some View {
        VStack(spacing: 10) {
            HStack(alignment: .bottom) {
                speedCluster
                Spacer()
                if model.navigating && !model.currentStreet.isEmpty {
                    Text(model.currentStreet)
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.blue,
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                }
            }
            if model.navigating {
                arrivalCard
            } else if model.freeDriving {
                freeDriveCard
            }
        }
    }

    private var speedCluster: some View {
        VStack(spacing: 8) {
            // Snelheidslimietbord (altijd zichtbaar, "–" als echt onbekend).
            ZStack {
                Circle().fill(.white)
                Circle().strokeBorder(Color.red, lineWidth: 7)
                Text(model.speedLimit.map {
                    "\(Format.speed(kmh: $0, units: model.store.settings.units))"
                } ?? "–")
                .font(.system(size: 24, weight: .heavy))
                .foregroundStyle(.black)
            }
            .frame(width: 62, height: 62)
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            // Huidige snelheid.
            VStack(spacing: 0) {
                Text("\(Format.speed(kmh: model.location.speedKmh, units: model.store.settings.units))")
                    .font(.system(size: 26, weight: .bold))
                Text(model.store.settings.units.label.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 62, height: 62)
            .glass(cornerRadius: 31)
        }
    }

    private var arrivalCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                arrivalColumn(Format.clock(Date().addingTimeInterval(model.remainingDuration)),
                              label: "aankomst")
                arrivalColumn(Format.duration(model.remainingDuration)
                                .replacingOccurrences(of: " min", with: ""),
                              label: "min.")
                arrivalColumn(Format.distance(model.remainingDistance,
                                              units: model.store.settings.units)
                                .replacingOccurrences(of: " km", with: "")
                                .replacingOccurrences(of: " mi", with: ""),
                              label: model.store.settings.units == .km ? "km" : "mi")
                Button {
                    model.haptic(.medium)
                    model.stopNavigation()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Color.red, in: Circle())
                }
                .accessibilityLabel("Stop navigatie")
            }
            HStack {
                if let updated = model.routeUpdatedAt {
                    Text("Route bijgewerkt om \(Format.clock(updated))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    shareArrival()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 42, height: 42)
                        .glass(cornerRadius: 21)
                }
                Button {
                    showSettings = true
                } label: {
                    Text("A")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 42, height: 42)
                        .glass(cornerRadius: 21)
                }
            }
        }
        .padding(18)
        .glass(cornerRadius: 30)
    }

    private func arrivalColumn(_ value: String, label: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.system(size: 27, weight: .bold)).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var freeDriveCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Vrij rijden").font(.headline)
                Text("Limiet en flitsers actief").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                model.stopNavigation()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(Color.red, in: Circle())
            }
        }
        .padding(16)
        .glass(cornerRadius: 28)
    }

    private func shareArrival() {
        let arrival = Format.clock(Date().addingTimeInterval(model.remainingDuration))
        let destination = model.routeDestination?.name ?? "mijn bestemming"
        UIPasteboard.general.string = "Ik kom om \(arrival) aan bij \(destination)."
        model.showToast("Aankomst gekopieerd om te delen.")
    }
}
