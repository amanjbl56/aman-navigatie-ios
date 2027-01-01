import SwiftUI

/// Routeplanning zoals Apple Maps: bestemming, alternatieven als kaarten,
/// zelf kiezen, dan Start.
struct RoutePlanningView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.routeDestination?.name ?? "Route")
                        .font(.title3.bold())
                        .lineLimit(1)
                    if let address = model.routeDestination?.address, !address.isEmpty {
                        Text(address).font(.subheadline)
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    if activePreferences {
                        Text(preferenceText)
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer()
                Button {
                    model.cancelPlanning()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                }
            }

            if model.planningRoute {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Routes berekenen met actueel verkeer…")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 12)
            } else {
                ForEach(Array(model.routeOptions.enumerated()), id: \.element.id) { index, route in
                    routeCard(route, index: index)
                }
                Button {
                    model.haptic(.medium)
                    model.startNavigation()
                } label: {
                    Text("Start")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(model.routeOptions.isEmpty)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private var activePreferences: Bool {
        let s = model.store.settings
        return s.avoidMotorway || s.avoidToll || s.avoidFerry
    }
    private var preferenceText: String {
        let s = model.store.settings
        var parts: [String] = []
        if s.avoidMotorway { parts.append("zonder snelweg") }
        if s.avoidToll { parts.append("zonder tol") }
        if s.avoidFerry { parts.append("zonder veerboot") }
        return "Voorkeur: " + parts.joined(separator: ", ")
    }

    private func routeCard(_ route: RouteOption, index: Int) -> some View {
        let selected = index == model.selectedRouteIndex
        let fastest = model.routeOptions.map(\.duration).min() ?? route.duration
        let difference = route.duration - fastest
        return Button {
            model.selectRoute(index)
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(Format.duration(route.duration))
                            .font(.title3.bold())
                        if !route.label.isEmpty {
                            Text(route.label)
                                .font(.caption.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(selected ? Color.accentColor : Color(.secondarySystemFill),
                                            in: Capsule())
                                .foregroundStyle(selected ? .white : .secondary)
                        }
                    }
                    Text("\(Format.distance(route.distance, units: model.store.settings.units))"
                         + " · aankomst \(Format.clock(route.arrival))"
                         + (difference > 60 ? " · +\(Format.duration(difference))" : ""))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
            }
            .padding(16)
            .background(Color(.secondarySystemFill),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5))
        }
        .buttonStyle(.plain)
    }
}
