import UIKit
import WebKit
import CoreLocation
import AVFoundation

/// Native shell rond de meegeleverde web-app (index.html in de app-bundle).
/// Verantwoordelijk voor: GPS-locatie (CoreLocation), gesproken aanwijzingen
/// (AVSpeechSynthesizer, Nederlands), scherm wakker houden tijdens navigatie
/// en persistente opslag (token/favorieten) in UserDefaults.
final class ViewController: UIViewController, WKScriptMessageHandler, CLLocationManagerDelegate {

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
        locationManager.distanceFilter = 3
        locationManager.activityType = .automotiveNavigation
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
        locationManager.startUpdatingHeading()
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
        default:
            break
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
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }
}
