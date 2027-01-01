//
//  FilterBar.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

struct FilterBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Filter", text: $model.filter.text)
                .textFieldStyle(.roundedBorder)
            Picker("Field", selection: $model.filter.field) {
                ForEach(FlowFilter.Field.allCases) { field in
                    Text(field.title).tag(field)
                }
            }
            .labelsHidden()
            .frame(width: 130)
            Spacer(minLength: 20)
            Picker("Content", selection: $model.filter.contentKind) {
                ForEach(FlowFilter.ContentKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .padding(.trailing, 20)
    }
}
