//
//  FlowListPane.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Main content pane combining the filter bar with either the live flow table
/// or the Saved API list.
struct FlowListPane: View {
    /// Shared app model supplying flows and the current source selection.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        VStack(spacing: 0) {
            if model.keychainAccessRequired {
                KeychainAccessBanner()
                Divider()
            }
            FilterBar()
            Divider()
            if model.sourceSelection == .savedAll {
                SavedAPICallsView()
            } else {
                ZStack {
                    FlowTableView(model: model)
                    if model.visibleCount == 0 {
                        Group {
                            if model.flowCount == 0 {
                                ContentUnavailableView(
                                    "No Flows Yet",
                                    systemImage: "arrow.left.arrow.right.circle",
                                    description: Text("Send traffic through \(model.listenAddress) to see it here.")
                                )
                            } else {
                                ContentUnavailableView(
                                    "No Flows Match the Filter",
                                    systemImage: "line.3.horizontal.decrease.circle",
                                    description: Text("Adjust the search or filter.")
                                )
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
