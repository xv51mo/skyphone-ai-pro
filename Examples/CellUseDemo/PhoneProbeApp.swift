import PhoneProbeCore
import SwiftUI
import UIKit

@main
struct PhoneProbeApp: App {
    @AppStorage("pro.appearance") private var appearance = "system"
    init() {
        SessionActivity.clearPreviousSessions()
        ContinuedWork.shared.prepareConfiguration()
    }
    var body: some Scene {
        WindowGroup {
            GlideHome()
                .environment(\.locale, Locale(identifier: "ar"))
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        }
    }
}
