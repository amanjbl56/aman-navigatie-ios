import UIKit
import WebKit
import CoreLocation
import AVFoundation

/// Native shell rond de meegeleverde web-app (index.html in de app-bundle).
/// Verantwoordelijk voor: GPS-locatie (CoreLocation), gesproken aanwijzingen
/// (AVSpeechSynthesizer, Nederlands), scherm wakker houden tijdens navigatie
/// en persistente opslag (token/favorieten) in UserDefaults.
final class ViewController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, CLLocationManagerDelegate {

    private var webView: WKWebView!
    private let locationManager = CLLocationManager()
    private let speechSynthesizer = AVSpeechSynthesizer()
    private let defaults = UserDefaults.standard
    private let storeKey = "aman.webStore"

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.93, green: 0.89, blue: 0.81, alpha: 1) // zacht beige

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let controller = config.userContentController
        controller.add(self, name: "aman")
        controller.addUserScript(makeBootstrapScript())

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        view.addSubview(webView)

        if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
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

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }
}
