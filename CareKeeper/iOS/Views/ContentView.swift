import SwiftUI

struct ContentView: View {
    @State private var selectedTab = 0
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    
    var body: some View {
        TabView(selection: $selectedTab) {
            CareeListView()
                .tabItem {
                    Label(
                        NSLocalizedString("Carees", comment: "Tab title for carees list"),
                        systemImage: "person.crop.rectangle.stack"
                    )
                }
                .tag(0)
            
            SharingView()
                .tabItem {
                    Label(
                        NSLocalizedString("Shared", comment: "Tab title for shared carees"),
                        systemImage: "person.2"
                    )
                }
                .tag(1)
        }
        // A notification tap opens on the Carees tab; CareeListView takes the target.
        .onReceive(deepLinkRouter.$pendingTarget.compactMap(\.self)) { _ in
            selectedTab = 0
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(DeepLinkRouter())
        .modelContainer(PreviewContainer.shared)
}
