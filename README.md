# 👑 Aman Navigatie (iOS)

Amaŋs persoonlijke navigatie-app voor iPhone, met de mooie Mapbox Standard
3D-kaart (zachte beige gebouwen, bomen en landmarks) en een rustige,
overzichtelijke Nederlandse interface (licht overdag, donker bij schemer/nacht).

Functies:

- Zoeken naar bestemmingen, routes met verkeer en alternatieven (de gekozen
  route kleurt mee met de verkeersdrukte: oranje/rood bij file), gesproken
  Nederlandse aanwijzingen, resterende tijd/afstand, aankomsttijd en
  automatische herberekening.
- **Thuis / Werk**: twee snelknoppen bovenaan. Eén keer instellen (tikken en
  adres kiezen), daarna start één tik direct de navigatie ernaartoe.
  Wijzigen/verwijderen via het potloodje, lang indrukken of Instellingen.
- **Categorieën in de buurt**: laadpalen, tankstations, parkeren,
  supermarkt, restaurant en apotheek — gesorteerd op afstand, met markers
  op de kaart. Ook tijdens het navigeren te openen (bliksemknop rechts),
  bijvoorbeeld om onderweg een laadpaal te zoeken.
- **Snelheid + snelheidslimiet**: ronde badges linksonder tijdens navigatie
  en vrij rijden. De limiet komt uit de routegegevens van Mapbox en wordt
  als verkeersbord getoond; onbekend betekent geen bord (er wordt nooit
  geraden). Rijd je harder dan de limiet, dan kleurt je snelheid rood.
- **Flitsers**: vaste flitspalen uit OpenStreetMap als rode markers op de
  kaart, met beeld- en stemwaarschuwing als er een op je route ligt
  (“Flitser over 300 m”). Aan/uit te zetten in Instellingen.
  Let op: OpenStreetMap kan onvolledig of verouderd zijn; mobiele
  controles en trajectcontroles staan er niet in.
- Favorieten en recente bestemmingen in een uitklapbaar onderpaneel,
  vrij-rijden/volgmodus, kompas (noord boven), lichtstand
  automatisch/dag/schemer/nacht en stem aan/uit in Instellingen.

De app is een native Swift-shell (GPS via CoreLocation, stem via
AVSpeechSynthesizer) rond een meegeleverde web-app met Mapbox GL JS.
Er staat **geen Mapbox-token in de code**: je voert je eigen publieke token
(`pk.…`) één keer in bij de eerste start; die blijft alleen op je iPhone
bewaard. Een geheime token (`sk.…`) wordt geweigerd.

- Bundle ID: `com.aman.mapboxnavigatie` (aanpasbaar in `project.yml`)
- Minimale iOS-versie: 16.0
- Internet is nodig voor kaarttegels, zoeken en routes (geen offline kaarten)

## De IPA bouwen via GitHub Actions

Je hebt hiervoor geen Mac nodig; GitHub bouwt op een macOS-runner.

1. Maak een nieuwe (privé) repository op GitHub, bijvoorbeeld
   `aman-navigatie-ios`.
2. Upload de volledige inhoud van deze map naar de repository
   (inclusief de verborgen map `.github`), of push via git:
   ```bash
   git init
   git add .
   git commit -m "Aman Navigatie iOS"
   git branch -M main
   git remote add origin https://github.com/<jouw-account>/aman-navigatie-ios.git
   git push -u origin main
   ```
3. Ga in de repository naar het tabblad **Actions**. De workflow
   “Bouw ongetekende IPA” start automatisch bij een push naar `main`,
   of start hem handmatig via **Run workflow**.
4. Wacht tot de run groen is (enkele minuten), open de run en download
   onderaan bij **Artifacts** het bestand `AmanNavigatie-unsigned-ipa`.
   Daarin zit `AmanNavigatie-unsigned.ipa`.

## Ondertekenen en installeren

De IPA is bewust **ongetekend**. Onderteken hem met je eigen betaalde
Apple Developer-account, bijvoorbeeld met Feather, ESign of AltStore,
of open het project in Xcode op een Mac en installeer rechtstreeks.
Met een betaald account blijft de app een jaar geldig zonder
herondertekening.

Wil je een andere bundle ID gebruiken (bijvoorbeeld omdat je
onderteken-tool dat vraagt), pas dan `PRODUCT_BUNDLE_IDENTIFIER` aan in
`project.yml` en laat Actions opnieuw bouwen — of wijzig de bundle ID
tijdens het ondertekenen in je tool.

## Eerste start

1. Open de app en sta locatiegebruik toe (“Bij gebruik van de app”).
2. Plak je publieke Mapbox-token (begint met `pk.`, te vinden op
   account.mapbox.com onder “Access tokens” → *Default public token*).
3. De 3D-kaart opent rond je locatie. Zoek een bestemming, kies een
   route en tik op **Start navigatie**.

Via de tandwielknop (Instellingen) kun je later een andere token invoeren,
de lichtstand kiezen (automatisch, dag, schemer, nacht), de gesproken
aanwijzingen en flitserwaarschuwingen aan/uit zetten en je thuis- en
werkadres wijzigen.

## Lokaal bouwen (optioneel, met Mac)

```bash
brew install xcodegen
xcodegen generate
open AmanNavigatie.xcodeproj
```

Kies daarna je eigen team bij *Signing & Capabilities* en bouw naar je
iPhone. Het Xcode-project wordt uit `project.yml` gegenereerd en staat
daarom niet in de repository.

## Structuur

```
AmanNavigatie/
  AppDelegate.swift      App-opstart
  ViewController.swift   WKWebView + GPS-/stem-/opslag-brug
  index.html             De volledige navigatie-web-app
  Info.plist             App-instellingen (o.a. locatie-toestemming)
  Assets.xcassets/       App-icoon (1024×1024)
project.yml              XcodeGen-projectdefinitie
.github/workflows/
  build-ipa.yml          GitHub Actions: bouwt de ongetekende IPA
```

@Aman 👑
