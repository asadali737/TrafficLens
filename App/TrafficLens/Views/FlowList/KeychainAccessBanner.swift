//
//  KeychainAccessBanner.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Banner prompting the user to grant keychain access so recording can start.
struct KeychainAccessBanner: View {
    /// Shared app model supplying the keychain message and start action.
    @Environment(AppModel.self) private var model

    /// The view's content.
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.trianglebadge.exclamationmark")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Keychain access required")
                    .font(.callout.weight(.semibold))
                Text(model.keychainMessage ?? "Start recording to grant access to the TrafficLens root certificate key.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button("Start Recording") {
                model.startRecordingWithKeychainAccess()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }
}
