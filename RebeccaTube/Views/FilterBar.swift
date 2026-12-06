import SwiftUI

/// Length, vibe, critics and services.
struct FilterBar: View {
    @Bindable var model: BrowseModel
    @State private var choosingServices = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("How long", selection: $model.length) {
                ForEach(Length.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            ChipRow(title: "Vibe", options: Vibe.available(for: model.length), selection: $model.vibe) { $0.rawValue }
            ChipRow(title: "Critics", options: CriticFilter.available(for: model.length), selection: $model.critics) { $0.rawValue }
            ChipRow(title: "Sort", options: SortOrder.allCases, selection: $model.sort) { $0.rawValue }

            Button {
                choosingServices = true
            } label: {
                Label(servicesLabel, systemImage: "tv")
            }
            #if os(tvOS)
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
            #else
            .buttonStyle(.bordered)
            #endif
        }
        .sheet(isPresented: $choosingServices) {
            ServicesSheet(selection: $model.services)
        }
    }

    private var servicesLabel: String {
        model.services.count == StreamingService.allCases.count
            ? "All services"
            : "\(model.services.count) of \(StreamingService.allCases.count) services"
    }
}

/// A horizontally scrolling row of selectable chips.
private struct ChipRow<Option: Hashable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(options, id: \.self) { option in
                        let isSelected = option == selection
                        Button {
                            selection = option
                        } label: {
                            Text(label(option))
                                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                #if !os(tvOS)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Capsule())
                                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                                #endif
                        }
                        #if os(tvOS)
                        .tint(isSelected ? .accentColor : nil)
                        .buttonStyle(.bordered)
                        .overlay(alignment: .bottom) {
                            if isSelected { Capsule().fill(.tint).frame(height: 4).padding(.horizontal, 20).offset(y: 8) }
                        }
                        #else
                        .buttonStyle(.plain)
                        #endif
                    }
                }
                #if os(tvOS)
                .padding(.vertical, 20)
                #endif
            }
            #if os(tvOS)
            .scrollClipDisabled()
            #endif
        }
        #if os(tvOS)
        // Up/Down stops at every row, even from a column where this row has no chip.
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
        #endif
    }
}

private struct ServicesSheet: View {
    @Binding var selection: Set<StreamingService>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(StreamingService.allCases) { service in
                    Toggle(isOn: Binding(
                        get: { selection.contains(service) },
                        set: { if $0 { selection.insert(service) } else { selection.remove(service) } }
                    )) {
                        Label {
                            Text(service.name)
                        } icon: {
                            Circle().fill(service.color).frame(width: 14, height: 14)
                        }
                    }
                }
            }
            .navigationTitle("Our services")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
