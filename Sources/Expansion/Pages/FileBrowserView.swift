import SwiftUI

struct FileBrowserView: View {
    var body: some View {
        VStack {
            List {
                Section {
                    ForEach(1...10, id: \.self) { index in
                        Text("Item \(index)")
                    }
                }
            }
        }
        .padding()
    }
}
