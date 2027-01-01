import UIKit
import WebKit
import CoreLocation
import AVFoundation

/// Native shell rond de meegeleverde web-app (index.html in de app-bundle).
/// Verantwoordelijk voor: GPS-locatie (CoreLocation), gesproken aanwijzingen
/// (AVSpeechSynthesizer, Nederlands), scherm wakker houden tijdens navigatie
/// en persistente opslag (token/favorieten) in UserDefaults.
/// Serveert de meegeleverde web-app via een eigen URL-schema
/// (amanapp://app/index.html) in plaats van loadFileURL.
///
/// Waarom: een pagina die via file:// laadt heeft in WKWebView een
/// "null"-origin. Mapbox GL decodeert rastertegels (satellietbeeld) in
/// een worker via createImageBitmap(Blob); met een null-origin breekt
/// dat in WebKit ("An error occured reading the Blob argument to
/// createImageBitmap") en blijft het satellietbeeld leeg, terwijl
/// vectorlagen/labels wel werken. Met een echt schema heeft de pagina
/// een normale origin (amanapp://app), werken blob-workers en CORS
/// zoals op een gewone website, en laadt het satellietbeeld wel.
/// De bridge (messageHandlers), bootstrap-injectie en tel:-links
/// werken hier onveranderd mee.
final class AppSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              url.host == "app",
              let fileURL = Bundle.main.url(forResource: "index", withExtension: "html"),
              let data = try? Data(contentsOf: fileURL) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": "text/html; charset=utf-8",
                "Content-Length": String(data.count),
                "Cache-Control": "no-store",
                "Access-Control-Allow-Origin": "*"
            ])!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // Eén klein HTML-bestand: er valt niets te annuleren.
    }
}

/// WKWebView zonder web-formulierbalk boven het toetsenbord
/// (de ^ v vink-balk verraadt meteen dat het een website is).
final class AmanWebView: WKWebView {
    override var inputAccessoryView: UIView? { nil }
}

final class ViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, CLLocationManagerDelegate {

    private var webView: AmanWebView!
    private var statusBarDark = false
    private let schemeHandler = AppSchemeHandler()
    private let locationManager = CLLocationManager()
    private let speechSynthesizer = AVSpeechSynthesizer()
    private let defaults = UserDefaults.standard
    private let storeKey = "aman.webStore"

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.93, green: 0.89, blue: 0.81, alpha: 1) // zacht beige

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // Vóór het aanmaken van de webView registreren (vereist door WebKit).
        config.setURLSchemeHandler(schemeHandler, forURLScheme: "amanapp")
        let controller = config.userContentController
        controller.add(self, name: "aman")
        controller.addUserScript(makeBootstrapScript())

        webView = AmanWebView(frame: view.bounds, configuration: config)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // Geen witte flits: zelfde zachte beige als de kaart/launch screen.
        webView.isOpaque = true
        webView.backgroundColor = UIColor(red: 0.93, green: 0.89, blue: 0.81, alpha: 1)
        webView.scrollView.backgroundColor = webView.backgroundColor
        // Native gevoel: pagina scrollt/zoomt/bouncet nooit als website;
        // alleen de lijsten in de app scrollen, zoals in iOS.
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.minimumZoomScale = 1
        webView.scrollView.maximumZoomScale = 1
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.allowsBackForwardNavigationGestures = false
        // Zoeken mag direct focus krijgen zonder extra tik.
        if webView.responds(to: Selector(("setKeyboardDisplayRequiresUserAction:"))) {
            webView.setValue(false, forKey: "keyboardDisplayRequiresUserAction")
        }
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        view.addSubview(webView)

        if let url = URL(string: "amanapp://app/index.html") {
            webView.load(URLRequest(url: url))
        }

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.activityType = .automotiveNavigation
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
        locationManager.startUpdatingHeading()
        // Laatst bekende locatie meteen sturen zodat de kaart direct
        // op de juiste plek staat, ook als een verse GPS-fix even duurt.
        if let cached = locationManager.location {
            sendLocation(cached)
        }
    }

    // MARK: - Bootstrap: opgeslagen gegevens (token, favorieten) injecteren

    private func makeBootstrapScript() -> WKUserScript {
        let stored = defaults.string(forKey: storeKey) ?? "{}"
        // Alleen geldige JSON injecteren; anders leeg object.
        let json = (try? JSONSerialization.jsonObject(with: Data(stored.utf8))) != nil ? stored : "{}"
        let source = "window.__amanNative = true; window.__amanStore = \(json);"
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    // MARK: - Berichten vanuit de web-app

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        switch action {
        case "saveStore":
            if let json = body["json"] as? String {
                defaults.set(json, forKey: storeKey)
            }
        case "speak":
            if let text = body["text"] as? String, !text.isEmpty {
                speak(text)
            }
        case "stopSpeaking":
            speechSynthesizer.stopSpeaking(at: .immediate)
        case "keepAwake":
            let on = (body["on"] as? Bool) ?? false
            UIApplication.shared.isIdleTimerDisabled = on
        case "haptic":
            playHaptic(kind: body["kind"] as? String ?? "light")
        case "statusBar":
            statusBarDark = (body["dark"] as? Bool) ?? false
            setNeedsStatusBarAppearanceUpdate()
        case "call":
            // SOS: alleen bellen na expliciete tik + bevestiging in de web-app.
            // Alleen cijfers toestaan, zodat hier nooit iets anders kan gebeuren.
            if let number = body["number"] as? String,
               !number.isEmpty,
               number.allSatisfy({ $0.isNumber }),
               let url = URL(string: "tel://\(number)") {
                UIApplication.shared.open(url)
            }
        default:
            break
        }
    }

    // tel:-links (SOS-fallback in de web-app) buiten de webview openen.
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url,
           let scheme = url.scheme, ["tel", "sms", "mailto"].contains(scheme) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    private func playHaptic(kind: String) {
        switch kind {
        case "success":
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case "medium":
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case "selection":
            UISelectionFeedbackGenerator().selectionChanged()
        default:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "nl-BE")
            ?? AVSpeechSynthesisVoice(language: "nl-NL")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speechSynthesizer.speak(utterance)
    }

    // MARK: - Locatie naar de web-app sturen

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        sendLocation(loc)
    }

    private func sendLocation(_ loc: CLLocation) {
        let speedKmh = loc.speed >= 0 ? loc.speed * 3.6 : 0
        let heading = loc.course >= 0 ? loc.course : -1
        let js = """
        window.__nativeLocation && window.__nativeLocation({
          lat: \(loc.coordinate.latitude),
          lon: \(loc.coordinate.longitude),
          speedKmh: \(speedKmh),
          heading: \(heading),
          accuracy: \(max(loc.horizontalAccuracy, 0))
        });
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func locationManager(_ manager: CLLocationManager,
                         didChangeAuthorization status: CLAuthorizationStatus) {
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            locationManager.startUpdatingLocation()
            if let cached = manager.location {
                sendLocation(cached)
            }
            if manager.accuracyAuthorization == .reducedAccuracy {
                sendLocationError("reduced")
            }
        } else if status == .denied || status == .restricted {
            sendLocationError("denied")
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let clError = error as? CLError, clError.code == .denied {
            sendLocationError("denied")
        } else {
            sendLocationError("unavailable")
        }
    }

    private func sendLocationError(_ status: String) {
        let js = "window.__nativeLocationError && window.__nativeLocationError({status: '\(status)'});"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        statusBarDark ? .lightContent : .darkContent
    }
}
