import SwiftUI

@Observable
final class GlobalState {
    var selectedThemeID: [Color] = Themes.Sky
}

struct ThemeEntry: Identifiable {
    let id: String
    let colors: [Color]
}

enum Themes {
    static var Sky: [Color] { [.blue, .mint] }
    static var EvilTerry: [Color] { [.red, .black] }
    static var ImGreen: [Color] { [.green, .green.exposureAdjust(-1)] }

    static var all: [ThemeEntry] {
        [
            ThemeEntry(id: "Sky", colors: Sky),
            ThemeEntry(id: "Evil Terry", colors: EvilTerry),
            ThemeEntry(id: "I'M GREEN", colors: ImGreen),
        ]
    }
}

struct NovaBoard: View {
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 20), count: 4)
    let apps: [AppEntry] = [
        AppEntry(id: ExpansionNovaApp.bundleID, type: ExpansionNovaApp.self)
    ]

    @State var Theme = Themes.Sky
    @State private var openApp: AppEntry?
    @State private var state = GlobalState()

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: Theme, startPoint: .top, endPoint: .bottom).frame(
                maxWidth: .infinity, maxHeight: .infinity
            ).ignoresSafeArea()

            VStack {
                LazyVGrid(columns: columns, spacing: 24) {
                    ForEach(apps.indices, id: \.self) { appIndex in
                        AppIcon(
                            app: apps[appIndex],
                            buttonFunction: {
                                openApp = apps[appIndex]
                            })
                    }
                }
                .padding(.top, 64)
                .padding(.horizontal)

                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()

            if openApp != nil {
                openApp?.type.init().makeRootView()
                    .frame(width: .infinity, height: .infinity)
                    .background(.background)
                    .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                    .ignoresSafeArea()
            }
        }.overlay(alignment: .bottomTrailing) {
            Button(action: {
                openApp = nil
            }) {
                Circle()
                    .fill(Theme[0])
                    .frame(width: 50, height: 50)
            }.padding(20).ignoresSafeArea()
        }
    }
}
//
// struct StatusBarView: View {
//     let onClockTap: () -> Void
//
//     var body: some View {
//         HStack {
//             TimelineView(.everyMinute) { context in
//                 Button(action: onClockTap) {
//                     Text(
//                         context.date.formatted(
//                             Date.FormatStyle()
//                                 .hour(.defaultDigits(amPM: .omitted))
//                                 .minute(.twoDigits))
//                     )
//                     .font(.system(size: 15, weight: .semibold))
//                     .monospacedDigit()
//                     .lineLimit(1)
//                     .fixedSize()
//                     .padding(.vertical, 6)
//                     .padding(.horizontal, 8)
//                     .contentShape(Rectangle())
//                 }
//                 .buttonStyle(.plain)
//             }
//
//             Spacer(minLength: 8)
//         }
//         .foregroundStyle(.white)
//         .padding(.horizontal, 16)
//         .frame(maxWidth: .infinity)
//         .frame(height: 44)
//     }
// }
