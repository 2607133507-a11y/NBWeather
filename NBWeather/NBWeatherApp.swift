import SwiftUI

extension Color {
    init(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 {
            let chars = Array(s)
            s = String([chars[0], chars[0], chars[1], chars[1], chars[2], chars[2]])
        }
        var val: UInt64 = 0
        Scanner(string: s).scanHexInt64(&val)
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

@main
struct NBWeatherApp: App {
    @State private var darkSkin: Bool = false
    @State private var barHex: String = "#f6f6f4"

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color(hexString: barHex).ignoresSafeArea()
                WebContainerView(onSkinChange: { dark, hex in
                    DispatchQueue.main.async {
                        self.darkSkin = dark
                        self.barHex = hex
                    }
                })
                .ignoresSafeArea()
            }
            .preferredColorScheme(darkSkin ? .dark : .light)
            .statusBarHidden(false)
        }
    }
}
