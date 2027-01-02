import SwiftUI

/// Instellingen zoals Apple Maps: hoofdpagina met gekleurde icoonvierkantjes,
/// samenvattingen en subpagina's. Alles op één plek, mooi gesorteerd.
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { MapSettingsView(model: model) } label: {
                        row(symbol: "map.fill", color: .green, title: "Kaart",
                            value: model.store.settings.mapMode == .satellite
                                ? "Satelliet" : "3D")
                    }
                    NavigationLink { NavigationSettingsView(model: model) } label: {
                        row(symbol: "arrow.triangle.turn.up.right.diamond.fill",
                            color: .blue, title: "Navigatie",
                            value: model.store.settings.voice ? "Stem aan" : "Stem uit")
                    }
                    NavigationLink { SafetySettingsView(model: model) } label: {
                        row(symbol: "shield.fill", color: .red, title: "Veiligheid",
                            value: model.store.settings.cameras ? "Flitsers aan" : "Flitsers uit")
                    }
                    NavigationLink { PlacesSettingsView(model: model) } label: {
                        row(symbol: "mappin.circle.fill", color: .orange, title: "Plaatsen",
                            value: "\(model.store.favorites.count) favorieten")
                    }
                    NavigationLink { LanguageSettingsView(model: model) } label: {
                        row(symbol: "globe", color: .teal, title: "Taal (stem & zoeken)",
                            value: Languages.def(model.store.language).name)
                    }
                    NavigationLink { AccountSettingsView(model: model) } label: {
                        row(symbol: "person.crop.circle.fill", color: .purple, title: "Account",
                            value: model.store.hasValidToken ? "Token ingesteld" : "Geen token")
                    }
                    NavigationLink { InfoSettingsView(model: model) } label: {
                        row(symbol: "info.circle.fill", color: .gray, title: "Info",
                            value: "Versie 9.1")
                    }
                }
            }
            .searchable(text: $query, prompt: "Zoek in instellingen")
            .navigationTitle("Instellingen")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Klaar") { dismiss() }
                }
            }
        }
    }

    private func row(symbol: String, color: Color, title: String, value: String) -> some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.gradient)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }
}

private struct SettingToggle: View {
    var symbol: String
    var color: Color
    var title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.gradient)
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct MapSettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            Section("Kaartweergave") {
                Picker("Modus", selection: $model.store.settings.mapMode) {
                    Text("3D").tag(MapMode.standard3D)
                    Text("Satelliet").tag(MapMode.satellite)
                }
                .pickerStyle(.segmented)
                Picker("Lichtstand", selection: $model.store.settings.light) {
                    ForEach(LightMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
            }
            Section {
                Text("3D toont de beige gebouwen, bomen en herkenningspunten van Mapbox Standard. Satelliet toont echt satellietbeeld met wegen en straatnamen.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Kaart")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct NavigationSettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            Section("Stem") {
                SettingToggle(symbol: "speaker.wave.2.fill", color: .blue,
                              title: "Gesproken aanwijzingen",
                              isOn: Binding(
                                get: { model.store.settings.voice },
                                set: { model.store.settings.voice = $0
                                       model.speech.enabled = $0 }))
                Button("Stem testen") {
                    model.speech.enabled = true
                    model.speech.speak("Over driehonderd meter sla je rechtsaf.")
                }
            }
            Section("Routes") {
                SettingToggle(symbol: "bolt.fill", color: .orange,
                              title: "Direct navigeren vanaf Thuis/Werk",
                              subtitle: "Uit = eerst routes zien en zelf kiezen",
                              isOn: $model.store.settings.directNav)
                SettingToggle(symbol: "arrow.triangle.branch", color: .green,
                              title: "Automatisch snellere route",
                              subtitle: "Controleert elke 3 minuten met actueel verkeer",
                              isOn: $model.store.settings.autoFasterRoute)
                SettingToggle(symbol: "road.lanes", color: .indigo,
                              title: "Snelwegen vermijden",
                              isOn: $model.store.settings.avoidMotorway)
                SettingToggle(symbol: "eurosign.circle.fill", color: .yellow,
                              title: "Tolwegen vermijden",
                              isOn: $model.store.settings.avoidToll)
                SettingToggle(symbol: "ferry.fill", color: .cyan,
                              title: "Veerboten vermijden",
                              isOn: $model.store.settings.avoidFerry)
            }
            Section("Kaart tijdens navigatie") {
                Picker("Oriëntatie", selection: $model.store.settings.orientation) {
                    ForEach(OrientationMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                Picker("Eenheden", selection: $model.store.settings.units) {
                    ForEach(UnitsMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
            }
        }
        .navigationTitle("Navigatie")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SafetySettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            Section {
                SettingToggle(symbol: "camera.fill", color: .red,
                              title: "Flitsers",
                              subtitle: "Vaste camera's uit OpenStreetMap, met stemwaarschuwing",
                              isOn: $model.store.settings.cameras)
                SettingToggle(symbol: "trafficlight.fill", color: .orange,
                              title: "Verkeerslichten",
                              subtitle: "Aankondiging; rood/groen is niet bekend",
                              isOn: $model.store.settings.trafficLights)
                SettingToggle(symbol: "gauge.with.dots.needle.67percent", color: .purple,
                              title: "Snelheidswaarschuwing",
                              isOn: $model.store.settings.speedWarn)
                SettingToggle(symbol: "cup.and.saucer.fill", color: .brown,
                              title: "Pauzeherinnering na 2 uur",
                              isOn: $model.store.settings.breakReminder)
            }
            Section {
                SOSButton(model: model)
                Text("Flitser-, rijstrook- en limietdata kunnen onvolledig zijn. Mobiele controles en trajectcontroles zitten er niet in.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Veiligheid")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PlacesSettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        List {
            Section("Snelkoppelingen") {
                placeRow(title: "Thuis", symbol: "house.fill", color: .orange,
                         place: model.store.home) { model.store.home = nil }
                placeRow(title: "Werk", symbol: "briefcase.fill", color: .blue,
                         place: model.store.work) { model.store.work = nil }
                placeRow(title: "Geparkeerd", symbol: "car.fill", color: .indigo,
                         place: model.store.parked) { model.store.parked = nil }
            }
            if !model.store.favorites.isEmpty {
                Section("Favorieten") {
                    ForEach(model.store.favorites) { place in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name)
                            if !place.address.isEmpty {
                                Text(place.address).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        model.store.favorites.remove(atOffsets: offsets)
                    }
                }
            }
            if !model.store.recents.isEmpty {
                Section("Recent") {
                    ForEach(model.store.recents) { place in
                        Text(place.name)
                    }
                    .onDelete { offsets in
                        model.store.recents.remove(atOffsets: offsets)
                    }
                    Button("Alle recente bestemmingen wissen", role: .destructive) {
                        model.store.recents = []
                    }
                }
            }
        }
        .navigationTitle("Plaatsen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }

    private func placeRow(title: String, symbol: String, color: Color,
                          place: Place?, clear: @escaping () -> Void) -> some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.gradient)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(place?.address.isEmpty == false ? place!.address
                     : (place?.name ?? "Niet ingesteld"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if place != nil {
                Button("Wis", role: .destructive, action: clear)
                    .font(.subheadline)
            }
        }
    }
}

struct AccountSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var draft = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section("Mapbox-token") {
                if model.store.hasValidToken {
                    Label("Publieke token ingesteld (pk.…)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("Nog geen token", systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                }
                SecureField("Plak hier je publieke token (pk.…)", text: $draft)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Token bewaren") {
                    let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if value.hasPrefix("sk.") {
                        message = "Dit is een geheime token (sk.). Gebruik alleen je publieke token (pk.)."
                    } else if !value.hasPrefix("pk.") {
                        message = "Een publieke Mapbox-token begint met pk."
                    } else {
                        model.store.token = value
                        model.api.token = value
                        draft = ""
                        message = "Token bewaard. De kaart laadt opnieuw."
                    }
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section {
                Text("Je token vind je op account.mapbox.com → Access tokens. Alleen de publieke token (pk.) invoeren; hij blijft alleen op je iPhone en staat nooit in de code.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct InfoSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var testing = false

    var body: some View {
        Form {
            Section("Verbinding") {
                LabeledContent("Status", value: model.network.isOnline
                               ? "Online · \(model.network.connectionType)" : "Offline")
                if let date = model.api.lastSuccess {
                    LabeledContent("Laatste geslaagde aanvraag", value: Format.clock(date))
                }
                if let date = model.api.lastRouteSuccess {
                    LabeledContent("Laatste route", value: Format.clock(date))
                }
                if let date = model.api.lastSearchSuccess {
                    LabeledContent("Laatste zoekopdracht", value: Format.clock(date))
                }
                Button(testing ? "Testen…" : "Verbinding testen") {
                    testing = true
                    Task {
                        model.connectionTestResult = await model.api.testConnection()
                        testing = false
                    }
                }
                .disabled(testing)
                if let result = model.connectionTestResult {
                    Text(result).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("Diagnose") {
                LabeledContent("Satelliet", value: model.satelliteStatus)
                LabeledContent("Snelheidslimiet-bron", value: model.speedLimitSource)
                if let error = model.lastMapError {
                    Text("Laatste kaartfout: \(error)")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("Beperkingen") {
                Text("De kaart, routes en zoekresultaten komen live van Mapbox; zonder internet werkt de app niet. Flitsers, verkeerslichten en snelheidslimieten komen uit OpenStreetMap en kunnen onvolledig zijn. De app is gemaakt voor België. Mobiele controles zitten er niet in.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Text("Aman Navigatie · versie 9.1 · @Aman 👑")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .navigationTitle("Info")
        .navigationBarTitleDisplayMode(.inline)
    }
}


struct LanguageSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    private var filtered: [LanguageDef] {
        query.isEmpty ? Languages.all
            : Languages.all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        List {
            Section {
                ForEach(filtered) { language in
                    Button {
                        model.haptic()
                        model.setLanguage(language.code)
                    } label: {
                        HStack {
                            Text(language.name).foregroundStyle(.primary)
                            Spacer()
                            if model.store.language == language.code {
                                Image(systemName: "checkmark")
                                    .font(.body.bold())
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            } footer: {
                Text("De taal geldt voor de stem, zoekresultaten, route-aanwijzingen en kaartlabels. De app-knoppen blijven Nederlands.")
            }
        }
        .searchable(text: $query, prompt: "Zoek een taal")
        .navigationTitle("Taal")
        .navigationBarTitleDisplayMode(.inline)
    }
}
