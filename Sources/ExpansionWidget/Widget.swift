import SwiftUI
import WidgetKit

@main struct Bundle: WidgetBundle {
    var body: some Widget {
        ExpansionWidget()
    }
}

struct ExpansionWidget: Widget {
    let kind = "ExpansionWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { _ in
            Text("?? apps installed")
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Static Widget")
        .description("Displays a static message.")
    }

    struct Entry: TimelineEntry {
        let date = Date()
    }

    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry {
            Entry()
        }

        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
            completion(Entry())
        }

        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            completion(Timeline(entries: [Entry()], policy: .never))
        }
    }
}
