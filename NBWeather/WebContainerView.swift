import SwiftUI
import WebKit
import CoreLocation
import UIKit

struct WebContainerView: UIViewRepresentable {
    var onSkinChange: (Bool, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSkinChange: onSkinChange)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        if #available(iOS 10.0, *) {
            config.mediaTypesRequiringUserActionForPlayback = []
        }
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "nbwBridge")
        let script = WKUserScript(source: Coordinator.bridgeJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        ucc.addUserScript(script)
        config.userContentController = ucc

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.allowsBackForwardNavigationGestures = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.bounces = true
        wv.scrollView.showsHorizontalScrollIndicator = false
        wv.backgroundColor = UIColor(red: 0.965, green: 0.965, blue: 0.957, alpha: 1)
        wv.scrollView.backgroundColor = wv.backgroundColor
        wv.isOpaque = true
        context.coordinator.webView = wv

        if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
            wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if context.coordinator.locationManager.authorizationStatus == .notDetermined {
                context.coordinator.locationManager.requestWhenInUseAuthorization()
            }
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "nbwBridge")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, CLLocationManagerDelegate {
        weak var webView: WKWebView?
        let locationManager = CLLocationManager()
        var pendingLocationIDs: [String] = []
        var lastLocation: CLLocation?
        let onSkinChange: (Bool, String) -> Void

        init(onSkinChange: @escaping (Bool, String) -> Void) {
            self.onSkinChange = onSkinChange
            super.init()
            locationManager.delegate = self
            locationManager.desiredAccuracy = kCLLocationAccuracyBest
        }

        static let bridgeJS = """
        (function() {
          if (window.__nbwBridgeInstalled) return;
          window.__nbwBridgeInstalled = true;
          var nextId = 1;
          var pending = {};
          function post(obj) {
            try { window.webkit.messageHandlers.nbwBridge.postMessage(obj); } catch(e) {}
          }
          window.__nbwGeoResolve = function(id, lat, lon, acc) {
            var p = pending[id];
            if (p) {
              delete pending[id];
              p.ok({ coords: { latitude: lat, longitude: lon, accuracy: acc || 10, altitude: null, altitudeAccuracy: null, heading: null, speed: null }, timestamp: Date.now() });
            }
          };
          window.__nbwGeoReject = function(id, code, msg) {
            var p = pending[id];
            if (p) {
              delete pending[id];
              if (p.err) p.err({ code: code || 2, message: msg || 'Location unavailable', PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 });
            }
          };
          window.AndroidBridge = {
            setBars: function(dark, hex) { post({ type: 'setBars', dark: !!dark, hex: String(hex || '#f6f6f4') }); },
            saveImage: function(durl, name) { post({ type: 'saveImage', data: String(durl), name: String(name || 'weather.png') }); }
          };
          try {
            Object.defineProperty(navigator, 'vibrate', { configurable: true, value: function(ms) { post({ type: 'haptic' }); return true; } });
          } catch(e) {}
          try {
            Object.defineProperty(navigator, 'geolocation', {
              configurable: true,
              value: {
                getCurrentPosition: function(success, error, opts) {
                  var id = String(nextId++);
                  pending[id] = { ok: success, err: error };
                  post({ type: 'getLocation', id: id });
                },
                watchPosition: function(success, error, opts) {
                  return this.getCurrentPosition(success, error, opts);
                },
                clearWatch: function() {}
              }
            });
          } catch(e) {}
        })();
        """

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            switch type {
            case "setBars":
                let dark = (body["dark"] as? Bool) ?? false
                let hex = (body["hex"] as? String) ?? "#f6f6f4"
                let color = UIColor(hexString: hex)
                DispatchQueue.main.async { [weak self] in
                    self?.webView?.backgroundColor = color
                    self?.webView?.scrollView.backgroundColor = color
                    self?.onSkinChange(dark, hex)
                }
            case "saveImage":
                let raw = (body["data"] as? String) ?? ""
                saveImageToAlbum(raw)
            case "getLocation":
                let id = (body["id"] as? String) ?? ""
                handleGetLocation(id)
            case "haptic":
                let gen = UIImpactFeedbackGenerator(style: .light)
                gen.impactOccurred()
            default:
                break
            }
        }

        private func saveImageToAlbum(_ raw: String) {
            var b64 = raw
            if let idx = raw.range(of: ",") {
                b64 = String(raw[idx.upperBound...])
            }
            guard let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
                  let image = UIImage(data: data) else {
                showToast("图片数据解析失败", ok: false)
                return
            }
            UIImageWriteToSavedPhotosAlbum(image, self, #selector(image(_:didFinishSavingWithError:contextInfo:)), nil)
        }

        @objc func image(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) {
            if error == nil {
                showToast("已保存到手机相册", ok: true)
            } else {
                showToast("保存失败：请在设置中允许访问照片", ok: false)
            }
        }

        private func showToast(_ text: String, ok: Bool) {
            let escaped = text.replacingOccurrences(of: "'", with: "\\'")
            let color = ok ? "#111318" : "#b91c1c"
            let js = """
            (function(){
              var old = document.getElementById('__nbwNativeToast');
              if (old) old.remove();
              var d = document.createElement('div');
              d.id = '__nbwNativeToast';
              d.textContent = '\(escaped)';
              d.style.cssText = 'position:fixed;left:50%;top:76px;transform:translateX(-50%);z-index:999999;padding:10px 18px;border-radius:999px;background:\(color);color:#fff;font-size:14px;font-weight:600;box-shadow:0 6px 24px rgba(0,0,0,0.25);pointer-events:none;transition:opacity 0.3s;font-family:-apple-system,sans-serif;';
              document.body.appendChild(d);
              setTimeout(function(){ d.style.opacity = '0'; setTimeout(function(){ d.remove(); }, 350); }, 2000);
            })();
            """
            webView?.evaluateJavaScript(js, completionHandler: nil)
        }

        private func handleGetLocation(_ id: String) {
            if let loc = lastLocation, Date().timeIntervalSince(loc.timestamp) < 5 {
                resolve(id, with: loc)
                return
            }
            pendingLocationIDs.append(id)
            switch locationManager.authorizationStatus {
            case .notDetermined:
                locationManager.requestWhenInUseAuthorization()
            case .authorizedWhenInUse, .authorizedAlways:
                locationManager.requestLocation()
            default:
                flushPendingWithError(code: 1, msg: "定位权限未开启，请在系统设置中允许定位")
            }
        }

        private func resolve(_ id: String, with loc: CLLocation) {
            let js = "window.__nbwGeoResolve('\(id)', \(loc.coordinate.latitude), \(loc.coordinate.longitude), \(loc.horizontalAccuracy));"
            webView?.evaluateJavaScript(js, completionHandler: nil)
        }

        private func flushPendingWithError(code: Int, msg: String) {
            let ids = pendingLocationIDs
            pendingLocationIDs.removeAll()
            let esc = msg.replacingOccurrences(of: "'", with: "")
            for id in ids {
                webView?.evaluateJavaScript("window.__nbwGeoReject('\(id)', \(code), '\(esc)');", completionHandler: nil)
            }
        }

        func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                if !pendingLocationIDs.isEmpty {
                    manager.requestLocation()
                }
            case .denied, .restricted:
                if !pendingLocationIDs.isEmpty {
                    flushPendingWithError(code: 1, msg: "定位权限未开启")
                }
            default:
                break
            }
        }

        func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            guard let loc = locations.last else { return }
            lastLocation = loc
            let ids = pendingLocationIDs
            pendingLocationIDs.removeAll()
            for id in ids {
                resolve(id, with: loc)
            }
        }

        func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
            if !pendingLocationIDs.isEmpty {
                flushPendingWithError(code: 2, msg: "暂时无法获取GPS坐标")
            }
        }
    }
}

private extension UIColor {
    convenience init(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var val: UInt64 = 0
        Scanner(string: s).scanHexInt64(&val)
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}
