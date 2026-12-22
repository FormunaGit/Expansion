import SwiftUI

enum cornerRad {
    static var component: CGFloat {
        if #available(iOS 19.0, *) { return 18 } else { return 12 }
    }
    static var platter: CGFloat {
        if #available(iOS 19.0, *) { return 26 } else { return 18 }
    }
}

struct SectionPlatter: ViewModifier {
    init() {}

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(
                Color(.secondarySystemBackground), in: .rect(cornerRadius: cornerRad.platter))
    }
}

struct ContentView: View {
    let body: some View = NavigationStack {
        List {
            Section {
                NavigationLink(destination: LarpView(), label: { Text("Larp Jailbreak") })
                NavigationLink(destination: FileBrowserView(), label: { Text("File Browser") })
                NavigationLink(destination: SymbolBrowserView(), label: { Text("SF Symbols") })
            }
        }.navigationTitle("Expansion")
        Spacer()
        Text("Made by Formuna").foregroundColor(.gray).font(.system(size: 12))
    }
}
