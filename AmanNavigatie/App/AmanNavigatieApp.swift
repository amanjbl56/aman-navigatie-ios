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
                .presentationDetents([.height(96), .fraction(0.45), .large],
                                     selection: $sheetDetent)
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.45)))
                .interactiveDismissDisabled()
                .presentationCornerRadius(32)
        }
        .onChange(of: model.navigating) { _, navigating in
            showSheet = !navigating && !model.freeDriving
        }
        .onChange(of: model.freeDriving) { _, free in
            showSheet = !free && !model.navigating
        }
        .onAppear {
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
            Text(model.routeDestination?.name ?? "")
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
        VStack {
            HStack {
                Spacer()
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
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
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
