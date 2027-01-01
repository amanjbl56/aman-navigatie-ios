# Aman Navigatie v9 — volledig native

Volledig native iOS-app (SwiftUI + Mapbox Maps SDK for iOS v11), als opvolger
van de WKWebView-shell (v1–v8 in `../mapbox-navigatie-ios/`). Zelfde bundle ID
(`com.aman.mapboxnavigatie`), dus installeren over v8 heen behoudt token,
Thuis/Werk, favorieten, recent en instellingen: bij eerste start leest de app
de oude store (`aman.webStore` in UserDefaults) in.

## Wat erin zit

- **Kaart**: Mapbox Standard 3D (beige gebouwen, bomen, landmarks) en
  Standard Satellite, native gerenderd door de SDK. Lichtstand
  automatisch/dag/schemering/nacht.
- **UI zoals Apple Maps**: bottom sheet met detents, zoekbalk + profielknop,
  favorieten, "Zoek in de buurt" als aan/uit-markers (geen lijst),
  winkelmerk-filter (27 merken, meerdere tegelijk), recent met
  lang-indrukken wissen, plaatskaart, routeplanning met alternatieven
  (Snelste / Kortste-zuinigste / Zonder snelweg), liquid glass
  (iOS 26 `glassEffect`, fallback materiaal).
- **Navigatie**: glass banner met manoeuvre + volgende straat + rijstroken +
  junction-waarschuwingen (verkeerslicht/stop/voorrang/spoorweg),
  snelheidslimietbord + snelheid, straatnaambordje, aankomst/min/km,
  centreer-knop na slepen, gesproken Nederlands, herberekenen bij afwijken,
  snellere-route-controle elke 3 minuten, verse routes met verkeer en
  verkeerskleuren.
- **Veiligheid**: vaste flitsers (camera-iconen) en verkeerslichten uit
  OpenStreetMap, limiet van route + huidige weg (OSM), te-hard-waarschuwing,
  pauzeherinnering, weer/gladheid, SOS (belt nooit automatisch).
- **Extra**: geparkeerde auto, routevoorkeuren (snelweg/tol/veerboot),
  oriëntatie rijrichting/noorden, aankomst delen, km/u of mph,
  offline-melding, diagnose + verbindingstest in Instellingen → Info.
- **Token**: alleen publieke token (`pk.`) invoeren in de app; `sk.` wordt
  geweigerd. Token staat alleen op het toestel, nooit in de repo.

## Structuur

```
AmanNavigatie/
  App/          AmanNavigatieApp.swift (root + sheet + onboarding), Glass.swift
  Map/          MapController.swift (native MapView, lagen, markers, camera)
  Models/       Models.swift, Store.swift (opslag + legacy-import)
  Navigation/   NavigationEngine.swift (AppModel + logica), NavigationOverlay.swift
  Routing/      RoutePlanningView.swift
  Search/       HomeSheetView.swift, PlaceAndBrands.swift
  Services/     MapboxAPI.swift (Search/Directions), Services.swift (OSM/weer/stem/locatie/netwerk)
  Settings/     SettingsView.swift (Apple-lijst + subpagina's + diagnose)
project.yml     XcodeGen, iOS 17+, MapboxMaps SPM vanaf 11.13.0
```

## Bouwroute (minste gedoe voor Amaŋ)

**Hergebruik de bestaande repo `amanjbl56/aman-navigatie-ios` en het bestaande
workflow-bestand.** De map heet bewust weer `AmanNavigatie/` en het icoon
staat als `icon-1024.png.b64` klaar, precies zoals de huidige workflow
verwacht (b64 decoderen → XcodeGen → xcodebuild → IPA → release `ipa-<run>`).
De enige aanvulling die de workflow nodig heeft is dat SPM-pakketten worden
opgelost; `xcodebuild` doet dat automatisch bij de eerste build, dus in
principe hoeft Amaŋ **niets** aan de workflow te veranderen.

Mocht de build toch vastlopen op pakketresolutie, dan is dit de complete
vervangende workflow (Amaŋ plakt hem zelf in
`.github/workflows/build-ipa.yml`, want Muse mag workflow-bestanden niet
pushen):

```yaml
name: Build IPA
on:
  push:
    branches: [main]
  workflow_dispatch:
permissions:
  contents: write
jobs:
  build:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4
      - name: Icoon herstellen
        run: base64 -d AmanNavigatie/Assets.xcassets/AppIcon.appiconset/icon-1024.png.b64 > AmanNavigatie/Assets.xcassets/AppIcon.appiconset/icon-1024.png
      - name: XcodeGen installeren
        run: brew install xcodegen
      - name: Project genereren
        run: xcodegen generate
      - name: Bouwen (ongesigneerd)
        run: |
          xcodebuild -project AmanNavigatie.xcodeproj -scheme AmanNavigatie \
            -sdk iphoneos -configuration Release \
            -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
      - name: IPA verpakken
        run: |
          mkdir -p Payload
          cp -R build/Build/Products/Release-iphoneos/AmanNavigatie.app Payload/
          zip -r AmanNavigatie-unsigned.ipa Payload
      - uses: actions/upload-artifact@v4
        with:
          name: AmanNavigatie-unsigned-ipa
          path: AmanNavigatie-unsigned.ipa
      - name: Release publiceren
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          gh release create "ipa-${{ github.run_number }}" AmanNavigatie-unsigned.ipa \
            --title "IPA ${{ github.run_number }}" --notes "Ongesigneerde IPA, zelf signeren." \
            || gh release upload "ipa-${{ github.run_number }}" AmanNavigatie-unsigned.ipa --clobber
```

Let op: de app wordt door de Mapbox SDK een stuk groter (tientallen MB).
Dat is normaal voor een native navigatie-app; Amaŋ vond grootte geen probleem.

## Eerlijke beperkingen

- Kaart/routes/zoeken hebben internet nodig; geen offline kaarten.
- Flitser-, verkeerslicht-, rijstrook- en limietdata kunnen onvolledig zijn;
  mobiele controles zitten er niet in.
- Verkeerslicht-aankondiging zegt niets over rood/groen.
