import SwiftUI

@main
struct WebAppMain: App {
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color(red: 0.855, green: 0.043, blue: 0.043).ignoresSafeArea()
                WebView()
                    .ignoresSafeArea(.keyboard)
            }
            
        }
    }
}
