import SwiftUI

@main
struct AmanNavigatieApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var sheetDetent: PresentationDetent = .fraction(0.45)
    @State private var showSheet = true

    var body: some View {
        ZStack {
            if model.store.hasValidToken {
                MapController(model: model)
                    .ignoresSafeArea()
                    .id(model.store.token) // kaart opnieuw opbouwen bij nieuwe token
            } else {
                Color(red: 0.93, green: 0.89, blue: 0.81).ignoresSafeArea()
            }

            if model.navigating || model.freeDriving {
                NavigationOverlay(model: model)
            } else {
                homeControls
            }

            VStack {
                if !model.network.isOnline {
                    Label("Geen internetverbinding — kaart en routes hebben internet nodig",
                          systemImage: "wifi.slash")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .glass(cornerRadius: 22, tint: .red.opacity(0.2))
                        .padding(.top, 6)
                }
                Spacer()
                if let toast = model.toast {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .glass(cornerRadius: 24)
                        .padding(.horizontal, 24)
                        .padding(.bottom, model.navigating || model.freeDriving ? 190 : 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.4), value: model.toast)
            .animation(.spring(duration: 0.4), value: model.network.isOnline)
        }
        .sheet(isPresented: $showSheet) {
            sheetContent
                .presentationDetents([.height(96), .fraction(0.45), .fraction(0.55), .large],
                                     selection: $sheetDetent)
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.45)))
                .interactiveDismissDisabled()
                .presentationCornerRadius(32)
        }
        // Instellingen/Winkels vanaf de root presenteren (niet vanuit de
        // hoofdsheet): sheet-in-sheet gaf ghost-rijen tijdens de overgang.
        .sheet(isPresented: $model.showSettings) {
            SettingsView(model: model)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(.systemBackground))
        }
        .sheet(isPresented: $model.showBrands) {
            BrandFilterView(model: model)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(.systemBackground))
        }
        .sheet(isPresented: $model.showChargerList) {
            ChargerListView(model: model)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(.systemBackground))
        }
        .onChange(of: model.searchActive) { _, active in
            // Zoeken: sheet rond het midden, zoekbalk niet bovenaan.
            withAnimation(.spring(duration: 0.35)) {
                sheetDetent = active ? .fraction(0.55) : .fraction(0.45)
            }
        }
        .onChange(of: model.navigating) { _, navigating in
            showSheet = !navigating && !model.freeDriving
        }
        .onChange(of: model.freeDriving) { _, free in
            showSheet = !free && !model.navigating
        }
        .onAppear {
            if !model.store.hasValidToken { sheetDetent = .large }
            model.location.start()
            model.loadWeather()
            if model.store.hasValidToken {
                model.restoreBrands()
                if let coordinate = model.location.coordinate {
                    model.refreshSpeedLimit(at: coordinate, force: true)
                }
            }
        }
        .alert("Je bent aangekomen", isPresented: $model.arrived) {
            Button("OK") {}
        } message: {
            Text(model.arrivedName)
        }
    }

    @ViewBuilder
    private var sheetContent: some View {
        if !model.store.hasValidToken {
            TokenOnboardingView(model: model)
        } else if model.routeDestination != nil {
            RoutePlanningView(model: model)
        } else if let place = model.selectedPlace {
            PlaceCardView(model: model, place: place)
                .onDisappear { model.selectedPlace = nil }
        } else {
            HomeSheetView(model: model)
        }
    }

    private var homeControls: some View {
        GeometryReader { geo in
            VStack {
                Spacer()
                if sheetDetent != .large {
                    HStack(alignment: .bottom) {
                        SpeedClusterView(model: model)
                        Spacer()
                        // Apple Maps-stijl: knoppen rechtsonder, net boven de sheet.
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
                            GlassCircleButton(symbol: "location.fill", active: model.following) {
                                model.mapCommand?(.centerOnUser)
                            }
                        }
                    }
                    .padding(.bottom, sheetBottomInset(geo.size.height))
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private func sheetBottomInset(_ height: CGFloat) -> CGFloat {
        // Limietbord net boven de sheet, nooit eronder of eroverheen.
        if sheetDetent == .height(96) { return 108 }
        if sheetDetent == .fraction(0.55) { return height * 0.55 + 12 }
        return height * 0.45 + 12
    }
}

/// Snelheidslimietbord + huidige snelheid (ook op de thuiskaart).
struct SpeedClusterView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(spacing: 8) {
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
}

/// Eerste start zonder token: uitleg + invoer. Token blijft op het toestel.
struct TokenOnboardingView: View {
    @ObservedObject var model: AppModel
    @State private var draft = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "map.fill")
                .font(.system(size: 44))
                .foregroundStyle(.green)
            Text("Welkom bij je navigatie")
                .font(.title.bold())
            Text("Voer één keer je publieke Mapbox-token in (begint met pk.). Je vindt hem op account.mapbox.com → Access tokens. Hij blijft alleen op je iPhone bewaard.")
                .foregroundStyle(.secondary)
            SecureField("pk.…", text: $draft)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(15)
                .background(Color(.secondarySystemFill),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let message {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
            Button {
                let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                if value.hasPrefix("sk.") {
                    message = "Dit is een geheime token (sk.). Gebruik alleen je publieke token (pk.)."
                } else if !value.hasPrefix("pk.") {
                    message = "Een publieke Mapbox-token begint met pk."
                } else {
                    model.store.token = value
                    model.api.token = value
                }
            } label: {
                Text("Starten")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
            }
            .buttonStyle(.borderedProminent)
            Spacer(minLength: 0)
        }
        .padding(24)
    }
}
