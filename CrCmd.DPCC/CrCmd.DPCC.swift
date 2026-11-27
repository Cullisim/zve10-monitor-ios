import SwiftUI

@main
struct CrCmd_DPCC: App {
    @UIApplicationDelegateAdaptor(MonitorAppDelegate.self) private var appDelegate
    @AppStorage("eulaAccepted") private var eulaAccepted = false

    var body: some Scene {
        WindowGroup {
            if eulaAccepted {
                ContentView()
            } else {
                EulaView()
            }
        }
    }
}
