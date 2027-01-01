//
//  InspectorDivider.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Thin horizontal divider that shows a resize cursor while hovered.
struct InspectorDivider: View {
    /// Whether the pointer is currently over the divider.
    @State private var isHovering = false
    /// Whether this view pushed a resize cursor that still needs popping.
    @State private var isCursorPushed = false

    /// The view's content.
    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 1)
        }
        .frame(height: 5)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering in
            guard hovering != isHovering else { return }
            isHovering = hovering
            if hovering {
                NSCursor.resizeUpDown.push()
                isCursorPushed = true
            } else if isCursorPushed {
                NSCursor.pop()
                isCursorPushed = false
            }
        }
        .onDisappear {
            if isCursorPushed {
                NSCursor.pop()
                isCursorPushed = false
            }
        }
    }
}
