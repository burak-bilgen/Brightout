import SwiftUI
import WidgetKit

@main
struct BrightoutWidgets: WidgetBundle {
    var body: some Widget {
        BrightoutWidget()
    }
}

struct BrightoutWidget: Widget {
    let kind: String = "com.forewiz.widget.weather"

    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: kind,
            provider: BrightoutWidgetProvider()
        ) { entry in
            BrightoutWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(WidgetL10n.text("widget_config_name"))
        .description(WidgetL10n.text("widget_config_desc"))
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryInline,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}
