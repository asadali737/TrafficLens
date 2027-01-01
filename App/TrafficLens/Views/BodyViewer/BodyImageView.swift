//
//  BodyImageView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

/// Displays a body payload as an image, or a placeholder when the bytes are not
/// a decodable image.
struct BodyImageView: View {
    /// Raw body bytes to decode as an image.
    let data: Data

    /// The view's content.
    var body: some View {
        if let image = NSImage(data: data) {
            ScrollView([.horizontal, .vertical]) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 600, maxHeight: 600)
                    .padding()
            }
        } else {
            ContentUnavailableView("Not an Image", systemImage: "photo")
        }
    }
}
