//
//  CertificateStatusBadge.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

/// Capsule badge showing the current certificate trust status.
struct CertificateStatusBadge: View {
    /// Status to display.
    let status: CertificateStatus

    /// Colour matching the status.
    private var color: Color {
        switch status {
        case .trusted: .green
        case .notTrusted: .orange
        case .expired: .red
        case .notCreated: .secondary
        }
    }

    /// The view's content.
    var body: some View {
        Text(status.title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}
