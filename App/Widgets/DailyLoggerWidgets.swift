import SwiftUI
import WidgetKit

@main
struct DailyLoggerWidgets: WidgetBundle {
    var body: some Widget {
        QuickLogWidget()
        NextUpWidget()
        HealthWidget()
    }
}
