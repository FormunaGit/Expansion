import SwiftUI

public protocol NovaBoardApp {
    /// Unique reverse-DNS ID (e.g., "com.formuna.calculator")
    static var bundleID: String { get }
    /// Name shown under the icon
    static var displayName: String { get }
    /// SF Symbol or bundled image name
    static var iconName: String { get }
    /// Accent color for the icon background
    static var iconColor: Color { get }

    init()
    @MainActor @ViewBuilder func makeRootView() -> AnyView
}

struct AppEntry: Identifiable {
    let id: String
    let type: any NovaBoardApp.Type
}

struct AppIcon: View {
    let app: AppEntry
    let buttonFunction: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Button(action: {
                buttonFunction()
            }) {
                ZStack {
                    SquircleShape()
                        .size(CGSize(width: 64, height: 64))
                        .fill(app.type.iconColor)
                        .frame(width: 64, height: 64)
                        .glassEffect(.regular.tint(app.type.iconColor), in: SquircleShape())
                    Image(systemName: app.type.iconName).foregroundColor(.white).font(.system(size: 32))
                }
            }

            Text(app.type.displayName)
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 64)
        }
        .frame(maxWidth: .infinity)
    }
}
