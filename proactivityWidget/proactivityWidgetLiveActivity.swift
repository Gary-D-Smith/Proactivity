//
//  proactivityWidgetLiveActivity.swift
//  proactivityWidget
//
//  Created by Gary Smith on 11/7/25.
//

import ActivityKit
import WidgetKit
import SwiftUI

struct proactivityWidgetAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        // Dynamic stateful properties about your activity go here!
        var emoji: String
    }

    // Fixed non-changing properties about your activity go here!
    var name: String
}

struct proactivityWidgetLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: proactivityWidgetAttributes.self) { context in
            // Lock screen/banner UI goes here
            VStack {
                Text("Hello \(context.state.emoji)")
            }
            .activityBackgroundTint(Color.cyan)
            .activitySystemActionForegroundColor(Color.black)

        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded UI goes here.  Compose the expanded UI through
                // various regions, like leading/trailing/center/bottom
                DynamicIslandExpandedRegion(.leading) {
                    Text("Leading")
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("Trailing")
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Bottom \(context.state.emoji)")
                    // more content
                }
            } compactLeading: {
                Text("L")
            } compactTrailing: {
                Text("T \(context.state.emoji)")
            } minimal: {
                Text(context.state.emoji)
            }
            .widgetURL(URL(string: "http://www.apple.com"))
            .keylineTint(Color.red)
        }
    }
}

extension proactivityWidgetAttributes {
    fileprivate static var preview: proactivityWidgetAttributes {
        proactivityWidgetAttributes(name: "World")
    }
}

extension proactivityWidgetAttributes.ContentState {
    fileprivate static var smiley: proactivityWidgetAttributes.ContentState {
        proactivityWidgetAttributes.ContentState(emoji: "😀")
     }
     
     fileprivate static var starEyes: proactivityWidgetAttributes.ContentState {
         proactivityWidgetAttributes.ContentState(emoji: "🤩")
     }
}

#Preview("Notification", as: .content, using: proactivityWidgetAttributes.preview) {
   proactivityWidgetLiveActivity()
} contentStates: {
    proactivityWidgetAttributes.ContentState.smiley
    proactivityWidgetAttributes.ContentState.starEyes
}
