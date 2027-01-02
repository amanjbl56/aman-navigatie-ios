import SwiftUI

/// Plaatskaart zoals Apple Maps.
struct PlaceCardView: View {
    @ObservedObject var model: AppModel
    let place: Place
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(place.name).font(.title2.bold())
                    if !place.address.isEmpty {
                        Text(place.address).foregroundStyle(.secondary)
                    }
                    if let distance = place.distance(from: model.location.coordinate) {
                        Text(Format.distance(distance, units: model.store.settings.units) + " van hier")
                            .font(.subheadline).foregroundStyle(.blue)
                    }
                }
                Spacer()
                Button {
                    // NIET dismiss(): deze kaart is inhoud van de hoofdsheet,
                    // dismiss() sloot de hele sheet (bug v9). Terug naar home.
                    model.selectedPlace = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                }
            }
            if let detail = place.detail {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(detail.components(separatedBy: "\n"), id: \.self) { line in
                        Text(line).font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(.secondarySystemFill),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            Button {
                model.haptic(.medium)
                model.selectedPlace = nil
                model.planRoute(to: place)
            } label: {
                Label("Route", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
            }
            .buttonStyle(.borderedProminent)

            HStack(spacing: 10) {
                actionButton(
                    symbol: model.store.isFavorite(place) ? "star.fill" : "star",
                    label: model.store.isFavorite(place) ? "Bewaard" : "Bewaar") {
                        model.store.toggleFavorite(place)
                    }
                actionButton(symbol: "house.fill", label: "Thuis") {
                    model.store.home = place
                    model.showToast("Thuis ingesteld.")
                }
                actionButton(symbol: "briefcase.fill", label: "Werk") {
                    model.store.work = place
                    model.showToast("Werk ingesteld.")
                }
                actionButton(symbol: "square.and.arrow.up", label: "Deel") {
                    UIPasteboard.general.string =
                        "\(place.name) — https://maps.apple.com/?q=\(place.latitude),\(place.longitude)"
                    model.showToast("Gekopieerd om te delen.")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private func actionButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            model.haptic()
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
                Text(label).font(.caption)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(Color(.secondarySystemFill),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Winkelmerk-filter: meerdere merken tegelijk aan/uit, alleen markers.
struct BrandFilterView: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private var filtered: [BrandDef] {
        query.isEmpty ? Brands.all
            : Brands.all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if !model.store.activeBrands.isEmpty {
                    Section {
                        Button("Alles wissen (\(model.store.activeBrands.count) actief)",
                               role: .destructive) {
                            model.clearBrands()
                        }
                    }
                }
                ForEach(Brands.groups, id: \.self) { group in
                    let brands = filtered.filter { $0.group == group }
                    if !brands.isEmpty {
                        Section(group) {
                            ForEach(brands) { brand in
                                brandRow(brand)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Zoek een winkel")
            .navigationTitle("Winkels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klaar") { dismiss() }
                }
            }
        }
    }

    private func brandRow(_ brand: BrandDef) -> some View {
        let active = model.store.activeBrands.contains(brand.name)
        return Button {
            model.toggleBrand(brand)
        } label: {
            HStack(spacing: 13) {
                ZStack {
                    Circle().fill(brand.color.gradient)
                    Text(brand.initial)
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                }
                .frame(width: 40, height: 40)
                Text(brand.name).foregroundStyle(.primary)
                Spacer()
                if active {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .font(.system(size: 22))
                }
            }
        }
    }
}

/// Laadpalenlijst, gesorteerd zoals gekozen (dichtstbij / kW / plaatsen).
struct ChargerListView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Sorteren", selection: $model.chargerSort) {
                        ForEach(ChargerSort.allCases, id: \.self) { sort in
                            Text(sort.rawValue).tag(sort)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                ForEach(model.sortedChargers) { place in
                    Button {
                        dismiss()
                        model.selectedPlace = place
                    } label: {
                        HStack(spacing: 13) {
                            IconCircle(symbol: "bolt.fill", color: .green, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name).foregroundStyle(.primary).lineLimit(1)
                                Text(subtitle(place))
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            if let kw = place.powerKW {
                                Text("\(Int(kw)) kW")
                                    .font(.subheadline.bold()).foregroundStyle(.green)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Laadpalen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klaar") { dismiss() }
                }
            }
        }
    }

    private func subtitle(_ place: Place) -> String {
        var parts: [String] = []
        if let distance = place.distance(from: model.location.coordinate) {
            parts.append(Format.distance(distance, units: model.store.settings.units))
        }
        if place.powerKW == nil { parts.append("kW onbekend") }
        if let price = place.pricePerKWh {
            parts.append("€\(String(format: "%.2f", price).replacingOccurrences(of: ".", with: ","))/kWh")
        } else { parts.append("prijs onbekend") }
        if let capacity = place.capacity { parts.append("\(capacity) plaatsen") }
        if !place.address.isEmpty { parts.append(place.address) }
        return parts.joined(separator: " · ")
    }
}
