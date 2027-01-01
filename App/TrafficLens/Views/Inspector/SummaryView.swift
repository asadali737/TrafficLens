//
//  SummaryView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Summary of a flow's general, timing, size, and connection details.
struct SummaryView: View {
    /// Flow being summarized.
    let flow: Flow

    /// The view's content.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                InspectorSection(title: "General") {
                    InspectorRow(label: "ID", value: "\(flow.id)")
                    InspectorRow(label: "Client", value: flow.clientApp)
                    InspectorRow(label: "State", value: Formatters.stateTitle(flow.state))
                    InspectorRow(label: "Transport", value: Formatters.transportTitle(flow.transport))
                    if let error = flow.error {
                        InspectorRow(label: "Error", value: error)
                    }
                    if let rule = flow.appliedRule {
                        InspectorRow(label: "Rule", value: rule)
                    }
                    if let original = flow.originalFlowID {
                        InspectorRow(label: "Original", value: "#\(original)")
                    }
                }
                InspectorSection(title: "Timing") {
                    InspectorRow(label: "Start", value: Formatters.dateTime(flow.timing.start))
                    InspectorRow(label: "DNS", value: Formatters.duration(flow.timing.dns))
                    InspectorRow(label: "Connect", value: Formatters.duration(flow.timing.connect))
                    InspectorRow(label: "TLS", value: Formatters.duration(flow.timing.tls))
                    InspectorRow(label: "First Byte", value: Formatters.duration(flow.timing.firstByte))
                    InspectorRow(label: "End", value: flow.timing.end.map(Formatters.dateTime) ?? "—")
                    InspectorRow(label: "Duration", value: Formatters.duration(flow.timing.duration))
                }
                InspectorSection(title: "Size") {
                    InspectorRow(label: "Bytes Sent", value: Formatters.bytes(flow.bytesSent))
                    InspectorRow(label: "Bytes Received", value: Formatters.bytes(flow.bytesReceived))
                    InspectorRow(label: "Request Body", value: Formatters.bytes(flow.request.bodySize))
                    InspectorRow(label: "Response Body", value: Formatters.bytes(flow.response?.bodySize ?? 0))
                }
                InspectorSection(title: "Connection") {
                    InspectorRow(label: "Host", value: flow.connection.remoteHost ?? "—")
                    InspectorRow(label: "IP", value: flow.connection.remoteIP ?? "—")
                    InspectorRow(label: "Port", value: flow.connection.remotePort.map(String.init) ?? "—")
                    InspectorRow(label: "TLS", value: flow.connection.tlsVersion ?? "—")
                    InspectorRow(label: "Cipher", value: flow.connection.cipherSuite ?? "—")
                    InspectorRow(label: "Certificate", value: flow.connection.certificateSubject ?? "—")
                    InspectorRow(label: "Expires", value: flow.connection.certificateExpiry.map(Formatters.dateTime) ?? "—")
                }
            }
            .padding(8)
        }
    }
}
