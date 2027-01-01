//
//  CertificateWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

struct CertificateWindow: View {
    @Environment(AppModel.self) private var model
    @State private var tab: CertificateTab = .automatic
    @State private var showResetConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CertificateHeaderView()
            Divider()
            Picker("Mode", selection: $tab) {
                Text("Automatic").tag(CertificateTab.automatic)
                Text("Manual").tag(CertificateTab.manual)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)
            Divider()
            ScrollView {
                switch tab {
                case .automatic:
                    CertificateAutomaticTab()
                case .manual:
                    CertificateManualTab()
                }
            }
            Divider()
            CertificateFooterView(showResetConfirmation: $showResetConfirmation)
        }
        .frame(minWidth: 640, minHeight: 540)
        .onAppear {
            model.createCertificateIfNeeded()
        }
        .alert("Reset all certificates?", isPresented: $showResetConfirmation) {
            Button("Reset", role: .destructive) {
                Task { await model.resetCertificates() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes trust, deletes the certificate and private key, and requires reinstalling the certificate on every Simulator.")
        }
    }
}
