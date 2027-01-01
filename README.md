# 👑 Aman Navigatie (iOS)

Amaŋs persoonlijke navigatie-app voor iPhone (versie 8.0), met de mooie
Mapbox Standard 3D-kaart (zachte beige gebouwen, bomen en landmarks) en een
rustige Nederlandse interface zoals Apple Maps: het beginscherm is bijna
alleen de kaart, met onderaan een sleepbare sheet (ingeklapt = alleen de
zoekbalk, half = favorieten + categorieën, groot = ook recent en vrij
rijden). De banner, onderbalk, sheet en knoppen zijn “liquid glass”
zoals Apple Maps: transparant met blur, zodat de kaart erdoorheen
schemert; de navigatie-onderbalk toont aankomst / minuten / km in drie
kolommen. Licht overdag, donker bij schemer/nacht. Alle voorkeuren staan
op één plek: de profielknop rechts in de zoekbalk (zoals Apple Maps)
opent Instellingen met subpagina's Kaart, Navigatie, Veiligheid,
Plaatsen, Account en Info, met zoekveld en samenvattingen.

Versie 8.0 herstelt wat in v7 nog stuk was en maakt de app voelbaar
native en modern: satelliet via de officiële Mapbox Standard
Satellite-stijl (met zelftest en automatische terugval naar een
raster-overlay met `slot`, omdat Mapbox Standard geen `beforeId`
kent), supermarkt met de juiste canonieke categorie-id `grocery`
(plus alternatieve ids en zoekterm-terugval), snelheidslimiet die
direct bij routestart wordt opgehaald (route-annotatie + OpenStreetMap
met herkansing en grotere zoekstraal), zoeklayout die nooit onder de
statusbalk schuift, een duidelijke Centreer-knop als je tijdens
navigatie de kaart verschuift, geen verborgen straatnaambordje meer,
haptics, geen web-formulierbalk boven het toetsenbord, en
verbindingszekerheid: offline-banner, automatische herkansing bij
netwerkhikjes en diagnose + "Verbinding testen" in
Instellingen → Info.

Versie 7.0 maakte de app vloeiend en herstelde satellietbeeld: de
web-app wordt nu via een eigen URL-schema (`amanapp://app/index.html`,
WKURLSchemeHandler) geserveerd in plaats van `loadFileURL`, zodat de
pagina een echte origin heeft en Mapbox' worker rastertegels
(satelliet) correct kan decoderen — dat was de oorzaak van de
"Blob argument to createImageBitmap"-fout en het lege satellietbeeld.
Verder: lichtere liquid glass (minder blur), camera-interpolatie met
requestAnimationFrame in plaats van een easeTo per GPS-tick, begrensde
pixelRatio en geen tegel-fade. Categorieën zijn pure aan/uit-
schakelaars (alleen markers, geen locatielijst), zoeken toont direct
favorieten/recent/categorieën in plaats van een leeg scherm, en
Thuis/Werk toont eerst de routes (Snelste / Kortste / Zonder snelweg)
om zelf te kiezen. Nieuw: winkelmerk-filter (alleen Aldi, Lidl,
Kruidvat … op de kaart), geparkeerde auto, routevoorkeuren (vermijd
snelwegen/tol/veerboten), kaartoriëntatie, aankomst delen, eenheden
km/u of mph, stemtest, en wissen zoals iOS: rij naar links slepen of
lang indrukken, met "Ongedaan maken".

Functies:

- Zoeken naar bestemmingen, routes met verkeer en alternatieven (de gekozen
  route kleurt mee met de verkeersdrukte: oranje/rood bij file), gesproken
  Nederlandse aanwijzingen, resterende tijd/afstand, aankomsttijd en
  automatische herberekening.
- **Thuis / Werk / favorieten**: ronde iconen in de sheet, zoals Apple
  Maps. Eén keer instellen (tikken en adres kiezen); daarna toont één
  tik eerst de routes om zelf te kiezen (Snelste route, Kortste route =
  minste kilometers als zuinigste benadering, en Zonder snelweg als die
  echt verschilt), daarna de Start-knop. Wie wil kan in Instellingen →
  Navigatie "Direct navigeren vanaf Thuis/Werk" aanzetten. Lang
  indrukken geeft een menu
  (wijzigen/verwijderen); kan ook via Instellingen → Plaatsen.
- **Lang indrukken op de kaart** plaatst een pin met acties: route
  hierheen, bewaar als favoriet, of stel in als Thuis/Werk.
- **Categorieën in de buurt**: laadpalen, tankstations, parkeren,
  supermarkt, restaurant en apotheek als pure aan/uit-schakelaar:
  tik = alleen markers op de kaart (geen lijst met locaties/afstanden),
  tweede tik = markers weg; meerdere tegelijk mag, actieve categorie
  heeft een vinkje. Tik op een marker voor de plaatskaart met Route.
  Ook tijdens het navigeren (bliksemknop → popover met dezelfde
  schakelaars).
- **Winkels (merkfilter)**: tik op "Winkels" en kies merken — Lidl,
  Aldi, Colruyt, Delhaize, Carrefour, Albert Heijn, Jumbo, Okay, Spar,
  Intermarché, Makro, Kruidvat, Action, Hema, Zeeman, Wibra, Blokker,
  IKEA, Gamma, Hubo, Brico, Dreamland, MediaMarkt, Fnac, Vanden Borre,
  Electro Depot en Decathlon, netjes gegroepeerd met zoekveld.
  Meerdere merken tegelijk (bijv. alleen Aldi + Lidl + Kruidvat):
  alleen die markers verschijnen, tweede tik haalt een merk weg,
  "Alles wissen" zet alles uit. De keuze wordt onthouden. Data via
  Mapbox Search Box (suggest per merk + category grocery_store,
  gefilterd op naam); een vestiging die Mapbox anders noemt kan
  gemist worden.
- **Geparkeerde auto**: "Parkeerplaats bewaren" in de sheet of via
  Instellingen → Plaatsen; verschijnt als "Geparkeerd" met afstand in
  favorieten en de lijst, route ernaartoe met één tik, verwijderen via
  lang indrukken, naar links slepen of Instellingen.
- **Wissen zoals iOS**: recente bestemmingen, favorieten en de
  geparkeerde auto wis je door de rij naar links te slepen (rode
  Wis-knop) of lang in te drukken (menu met Route, Thuis/Werk maken,
  Wis) — met "Ongedaan maken" in de melding. Ook in Instellingen →
  Plaatsen (favorieten beheren, recent wissen).
- **Snelheid + snelheidslimiet**: ronde badges linksonder tijdens navigatie
  en vrij rijden; het limietbord staat er altijd naast. De limiet komt
  uit de routegegevens van Mapbox (ook van nabije segmenten als het
  huidige stuk onbekend is) en anders uit OpenStreetMap voor de weg waar
  je staat. Echt onbekend toont het bord “–” (er wordt nooit geraden).
  Rijd je harder dan de limiet, dan kleurt je snelheid rood.
- **Flitsers**: vaste flitspalen uit OpenStreetMap als herkenbaar
  camera-icoon (witte camera op rode badge) op de kaart, met beeld- en
  stemwaarschuwing als er een op je route ligt
  (“Flitser over 300 m”). Aan/uit te zetten in Instellingen.
  Let op: OpenStreetMap kan onvolledig of verouderd zijn; mobiele
  controles en trajectcontroles staan er niet in.
- **Rijstrookbegeleiding**: binnen 500 m van een manoeuvre toont de banner
  de rijstroken met pijlen; de juiste stroken lichten blauw op. Alleen
  waar Mapbox die data heeft — anders blijft de balk netjes weg.
- **Verkeerslichten en kruispunten**: de banner meldt een verkeerslicht,
  stopbord, voorrang verlenen of spoorwegovergang op je route, met
  afstand (spoorwegovergang ook met stem). De app toont alleen dát er
  een verkeerslicht is, niet of het rood of groen is. Verkeerslichten
  staan ook als klein verkeerslicht-icoon op de kaart (OpenStreetMap,
  aan/uit in Instellingen).
- **Altijd de nieuwste route**: routes worden bij elke start,
  herberekening en thuis/werk/categorie-start vers opgehaald bij Mapbox
  (driving-traffic, nooit uit cache; er worden geen routes opgeslagen).
  Tijdens het navigeren controleert de app elke 3 minuten — en direct
  als je terugkeert in de app — of er een duidelijk snellere route is
  (minstens 2 minuten én 5% sneller). Zo ja, dan schakelt hij automatisch
  over met een melding in beeld en met stem (niet vlak voor een
  manoeuvre). Anders worden aankomsttijd en verkeerskleuren stil
  bijgewerkt. In de onderbalk zie je “route bijgewerkt om HH:MM”.
  Aan/uit te zetten in Instellingen (“Automatisch snellere route”).
  Ook de kaart zelf is actueel: Mapbox Standard levert altijd de
  nieuwste kaarttegels.
- **Extra veiligheid**:
  - Stem waarschuwt als je meer dan 5 km/u te hard rijdt
    (“Je rijdt te hard, maximum is …”), maximaal 1× per 2 minuten.
  - Scherpe-bocht-waarschuwing in beeld en met stem bij hogere snelheid
    op snellere wegen.
  - Pauzeherinnering na 2 uur onafgebroken rijden, met knop om een
    parkeerplaats te zoeken.
  - Weerchip op het startscherm (Open-Meteo, geen sleutel nodig) en
    waarschuwing bij kans op gladheid, zware regen of onweer.
  - SOS (Instellingen → Veiligheid, en onderaan in de grote sheet):
    bel 112 na bevestiging of
    kopieer je locatie om te delen. Er wordt nooit automatisch gebeld.
  Alle veiligheidsfuncties zijn apart aan/uit te zetten in Instellingen
  en falen stil als een datadienst onbereikbaar is — de navigatie zelf
  blijft altijd werken.
- **Kaartmodus 3D of Satelliet**: kies met de lagenknop rechts op de
  kaart (kleine popover met twee opties, ook tijdens het navigeren) of
  in Instellingen → Kaart.
  3D is de Mapbox Standard-kaart met gebouwen en lichtstanden;
  Satelliet legt satellietbeeld als laag over dezelfde kaart, met wegen
  en labels erboven en extra contrastrijke routelijn — er wordt geen
  kaartstijl gewisseld, dus route, markers en navigatie lopen altijd
  gewoon door. Je keuze wordt onthouden; 3D is de standaard.
  Technische kaartfouten komen nooit meer als Engelse melding in beeld;
  alleen als satelliet echt niet laadt, verschijnt één vriendelijke
  Nederlandse melding.
- **Routevoorkeuren** (Instellingen → Navigatie): vermijd snelwegen,
  tolwegen en/of veerboten (Directions `exclude=`), toegepast op
  routeplanning, herberekening en snellere-route-controle; de
  routeplanning meldt als een voorkeur actief is. Verder in
  Instellingen: kaartoriëntatie tijdens navigatie (rijrichting of
  noorden boven), eenheden km/u of mph (snelheid, limiet, afstanden en
  gesproken limiet consequent), stemtest, en aankomst delen via de
  deelknop in de navigatie-onderbalk.
- Favorieten en recente bestemmingen in de sheet, vrij-rijden/volgmodus,
  kompas (verschijnt als de kaart gedraaid is), tijdens navigatie de
  kaart even verschuiven om vooruit te kijken (locatieknop volgt weer),
  vriendelijk aankomstscherm, lichtstand automatisch/dag/schemer/nacht
  en alle schakelaars in Instellingen.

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
3. De 3D-kaart opent rond je locatie. Sleep de sheet onderaan omhoog of
   tik in de zoekbalk, zoek een bestemming, kies een route en tik op
   **Start navigatie**.

Via de tandwielknop naast de zoekbalk (Instellingen) staan alle
voorkeuren op één plek: kaartmodus en lichtstand, stem en route-opties,
veiligheidsfuncties, thuis/werk, je Mapbox-token en info (met
versienummer).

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
