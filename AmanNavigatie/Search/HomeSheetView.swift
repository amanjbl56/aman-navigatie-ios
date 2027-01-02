import SwiftUI
import CoreLocation

/// Bottom sheet zoals Apple Maps: zoekbalk + profielknop, favorieten,
/// Zoek in de buurt (aan/uit-markers), winkels-merkfilter, recent.
struct HomeSheetView: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var searching = false
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                searchBar
                if !query.isEmpty {
                    searchResults
                } else {
                    if let weather = model.weather { weatherChip(weather) }
                    favoritesSection
                    nearbySection
                    if model.activeCategories.contains("charging_station") {
                        chargerSortBar
                    }
                    recentsSection
                    actionsSection
                    statusLine
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Zoekbalk

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Zoek een plaats of adres", text: $query)
                    .font(.system(size: 17))
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onChange(of: query) { _, newValue in scheduleSearch(newValue) }
                    .onChange(of: searchFocused) { _, focused in
                        model.searchActive = focused || !query.isEmpty
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                        results = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(Color(.secondarySystemFill),
                        in: RoundedRectangle(cornerRadius: 23, style: .continuous))

            if searchFocused || !query.isEmpty {
                Button("Annuleer") {
                    query = ""
                    results = []
                    searchFocused = false
                }
                .font(.system(size: 17))
            } else {
                Button {
                    model.haptic()
                    model.showSettings = true
                } label: {
                    ZStack {
                        Circle().fill(LinearGradient(
                            colors: [.blue, .purple], startPoint: .topLeading,
                            endPoint: .bottomTrailing))
                        Text("A")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Instellingen")
            }
        }
    }

    private func scheduleSearch(_ text: String) {
        searchTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { results = []; searching = false; return }
        searching = true
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            do {
                let found = try await model.api.search(trimmed, near: model.location.coordinate)
                guard !Task.isCancelled, query.trimmingCharacters(in: .whitespaces) == trimmed
                else { return }
                results = found
            } catch {
                guard !Task.isCancelled else { return }
                results = []
                model.showToast((error as? LocalizedError)?.errorDescription ?? "Zoeken mislukt.")
            }
            searching = false
        }
    }

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 0) {
            if searching {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Zoeken…").foregroundStyle(.secondary)
                }
                .padding(.vertical, 14)
            } else if results.isEmpty {
                Text("Geen resultaten voor “\(query)”.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 14)
            }
            ForEach(results) { place in
                placeRow(place, symbol: "mappin.circle.fill", color: .red)
                Divider().padding(.leading, 52)
            }
        }
    }

    // MARK: Secties

    private func weatherChip(_ weather: WeatherInfo) -> some View {
        HStack(spacing: 7) {
            Image(systemName: weather.symbol).foregroundStyle(.blue)
            Text("\(Int(weather.temperature.rounded()))°C").fontWeight(.semibold)
            Text(weather.label).foregroundStyle(.secondary)
            if weather.icyRisk {
                Text("· kans op gladheid").foregroundStyle(.orange)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemFill), in: Capsule())
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Favorieten").font(.title3.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 18) {
                    favoriteItem(place: model.store.home, label: "Thuis",
                                 symbol: "house.fill", color: .orange, kind: .home)
                    favoriteItem(place: model.store.work, label: "Werk",
                                 symbol: "briefcase.fill", color: .blue, kind: .work)
                    if let parked = model.store.parked {
                        favoriteItem(place: parked, label: "Geparkeerd",
                                     symbol: "car.fill", color: .indigo, kind: .parked)
                    }
                    ForEach(model.store.favorites) { place in
                        favoriteItem(place: place, label: place.name,
                                     symbol: "star.fill", color: .purple, kind: .favorite)
                    }
                    VStack(spacing: 7) {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.secondary.opacity(0.5),
                                              style: StrokeStyle(lineWidth: 1.6, dash: [5, 4]))
                            Image(systemName: "plus")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 56, height: 56)
                        Text("Toevoegen").font(.caption)
                    }
                    .frame(width: 72)
                    .onTapGesture {
                        model.showToast("Zoek een plaats en bewaar hem als favoriet.")
                        searchFocused = true
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private enum FavoriteKind { case home, work, parked, favorite }

    private func favoriteItem(place: Place?, label: String, symbol: String,
                              color: Color, kind: FavoriteKind) -> some View {
        VStack(spacing: 7) {
            IconCircle(symbol: symbol, color: place == nil ? .gray : color)
            Text(label)
                .font(.caption)
                .lineLimit(1)
            if let place, let distance = place.distance(from: model.location.coordinate) {
                Text(distance < 300 ? "In de buurt"
                     : Format.distance(distance, units: model.store.settings.units))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if place == nil {
                Text("Instellen").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 72)
        .contentShape(Rectangle())
        .onTapGesture {
            model.haptic()
            if let place {
                if model.store.settings.directNav && (kind == .home || kind == .work) {
                    model.planRoute(to: place)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        if !model.routeOptions.isEmpty { model.startNavigation() }
                    }
                } else {
                    model.planRoute(to: place)
                }
            } else {
                model.showToast("Zoek het adres en kies ‘Als \(label) instellen’.")
                searchFocused = true
            }
        }
        .contextMenu {
            if let place {
                Button { model.planRoute(to: place) } label: {
                    Label("Route hierheen", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                }
                Button(role: .destructive) {
                    switch kind {
                    case .home: model.store.home = nil
                    case .work: model.store.work = nil
                    case .parked: model.store.parked = nil
                    case .favorite: model.store.favorites.removeAll { $0.id == place.id }
                    }
                } label: { Label("Wis", systemImage: "trash") }
            }
        }
    }

    private var nearbySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Zoek in de buurt").font(.title3.bold())
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 18) {
                ForEach(Categories.all) { def in
                    categoryItem(def)
                }
                VStack(spacing: 7) {
                    ZStack(alignment: .topTrailing) {
                        IconCircle(symbol: "storefront.fill", color: .teal)
                        if !model.store.activeBrands.isEmpty {
                            Text("\(model.store.activeBrands.count)")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(4)
                                .background(Color.blue, in: Circle())
                                .offset(x: 5, y: -5)
                        }
                    }
                    Text("Winkels").font(.caption)
                }
                .onTapGesture {
                    model.haptic()
                    model.showBrands = true
                }
            }
        }
    }

    private func categoryItem(_ def: CategoryDef) -> some View {
        let active = model.activeCategories.contains(def.id)
        return VStack(spacing: 7) {
            ZStack(alignment: .topTrailing) {
                IconCircle(symbol: def.symbol, color: def.color)
                    .overlay(Circle().strokeBorder(
                        active ? Color.accentColor : .clear, lineWidth: 3)
                        .padding(-3))
                if active {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.white, Color.accentColor)
                        .font(.system(size: 19))
                        .offset(x: 5, y: -5)
                }
            }
            Text(def.label).font(.caption).lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.toggleCategory(def) }
    }

    private var chargerSortBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Laadpalen sorteren").font(.headline)
                Spacer()
                Button("Lijst") { model.showChargerList = true }
                    .font(.subheadline.bold())
            }
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ChargerSort.allCases, id: \.self) { sort in
                    Button {
                        model.haptic()
                        model.chargerSort = sort
                    } label: {
                        Text(sort.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(model.chargerSort == sort
                                        ? Color.accentColor : Color(.secondarySystemFill),
                                        in: Capsule())
                            .foregroundStyle(model.chargerSort == sort ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            }
            if let best = model.sortedChargers.first {
                Text("Beste keuze: \(best.name)"
                     + (best.powerKW.map { " · tot \(Int($0)) kW" } ?? " · kW onbekend"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var recentsSection: some View {
        Group {
            if !model.store.recents.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recent").font(.title3.bold())
                    ForEach(model.store.recents.prefix(6)) { place in
                        placeRow(place, symbol: "clock.fill", color: .gray)
                            .contextMenu {
                                Button { model.planRoute(to: place) } label: {
                                    Label("Route hierheen", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                }
                                Button(role: .destructive) {
                                    model.store.recents.removeAll { $0.id == place.id }
                                } label: { Label("Wis", systemImage: "trash") }
                            }
                        Divider().padding(.leading, 52)
                    }
                }
            }
        }
    }

    private func placeRow(_ place: Place, symbol: String, color: Color) -> some View {
        Button {
            model.haptic()
            model.selectedPlace = place
        } label: {
            HStack(spacing: 13) {
                IconCircle(symbol: symbol, color: color, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).font(.body).foregroundStyle(.primary).lineLimit(1)
                    if !place.address.isEmpty {
                        Text(place.address)
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if let distance = place.distance(from: model.location.coordinate) {
                    Text(Format.distance(distance, units: model.store.settings.units))
                        .font(.subheadline)
                        .foregroundStyle(.blue)
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var actionsSection: some View {
        HStack(spacing: 12) {
            Button {
                model.haptic()
                model.startFreeDrive()
            } label: {
                Label("Vrij rijden", systemImage: "location.north.fill")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
            }
            .buttonStyle(.borderedProminent)
            .tint(.primary)
            Button {
                model.haptic()
                if let coordinate = model.location.coordinate {
                    model.store.parked = Place(name: "Geparkeerd", address: "",
                                               latitude: coordinate.latitude,
                                               longitude: coordinate.longitude)
                    model.showToast("Parkeerplaats bewaard.")
                } else {
                    model.showToast("Nog geen locatie. Wacht even op GPS.")
                }
            } label: {
                Label("Parkeerplaats", systemImage: "parkingsign")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var statusLine: some View {
        VStack(spacing: 10) {
            if model.location.denied {
                Text("Locatie is geweigerd. Zet locatie aan in iOS-instellingen → Privacy → Locatievoorzieningen.")
                    .font(.footnote).foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            } else if model.location.coordinate == nil {
                Text("Locatie zoeken…").font(.footnote).foregroundStyle(.secondary)
            } else if model.location.reducedAccuracy {
                Text("Locatie is onnauwkeurig. Zet ‘Exacte locatie’ aan voor deze app.")
                    .font(.footnote).foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            } else {
                Text("Locatie actief · nauwkeurig tot ±\(Int(max(model.location.accuracy, 0))) m")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            SOSButton(model: model)
        }
        .frame(maxWidth: .infinity)
    }
}

/// SOS: belt nooit automatisch; eerst bevestigen.
struct SOSButton: View {
    @ObservedObject var model: AppModel
    @State private var confirm = false
    var body: some View {
        Button("SOS — bel 112 of deel je locatie") { confirm = true }
            .font(.subheadline.bold())
            .foregroundStyle(.red)
            .confirmationDialog("SOS", isPresented: $confirm, titleVisibility: .visible) {
                Button("Bel 112", role: .destructive) {
                    if let url = URL(string: "tel://112") {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Kopieer mijn locatie") {
                    if let coordinate = model.location.coordinate {
                        UIPasteboard.general.string =
                            "https://maps.apple.com/?q=\(coordinate.latitude),\(coordinate.longitude)"
                        model.showToast("Locatie gekopieerd.")
                    }
                }
                Button("Annuleer", role: .cancel) {}
            } message: {
                Text("112 wordt alleen gebeld als je hieronder tikt.")
            }
    }
}
