import CullioCore
import SwiftUI

/// Groups by year, month, day and place, with the time slider above them.
struct SidebarView: View {
    @Bindable var model: LibraryModel
    @FocusState private var isSliderFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: Binding(
                get: { model.selection },
                // Collapsing a section clears the list's selection; keep showing the group.
                set: { if let id = $0 { model.selection = id } }
            )) {
                ForEach(model.years, id: \.sidebarItem) { DateSectionView(model: model, section: $0) }
            }
            // Approving moves on to the next group, which may be out of sight. If its section was collapsed, the list
            // has no row for it until after this update.
            .onChange(of: model.selection) { _, item in
                guard let item else { return }
                DispatchQueue.main.async { withAnimation { proxy.scrollTo(item) } }
            }
        }
        .toolbar { ToolbarItem { filterMenu } }
        .safeAreaBar(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Taken within")
                    Spacer()
                    Text("\(Int(model.window / 60)) min").monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: $model.window, in: 60...900, step: 60) { Text("Taken within") }
                    .labelsHidden()
                    .focused($isSliderFocused)
                    .onChange(of: isSliderFocused) { model.isSliderFocused = isSliderFocused }
                    .onDisappear { model.isSliderFocused = false }
                    .accessibilityValue("\(Int(model.window / 60)) minutes")
            }
            .help("The longest pause between two photos of the same group")
            .disabled(model.isDeleting)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .safeAreaBar(edge: .bottom) {
            Group {
                if case .scanning(let done, let total) = model.phase {
                    HStack {
                        ProgressView(value: total > 0 ? Double(done) / Double(total) : nil)
                        Button("Cancel") { model.cancelScan() }.controlSize(.small)
                    }
                } else {
                    Text("\(model.range.rawValue): \(counted(model.groups.count, "group")) in \(counted(model.photoCount, "photo"))."
                        + (model.skippedCount == 0 ? "" : " \(model.skippedCount) couldn't be read."))
                }
            }
            .font(.caption).foregroundStyle(.secondary).padding(8)
        }
        // The default fades rows out gradually, and they still show faintly behind the text.
        .scrollEdgeEffectStyle(.hard, for: .bottom)
    }

    private var filterMenu: some View {
        Menu("Filter", systemImage: "line.3.horizontal.decrease") {
            FilterOptions(model: model)
            Divider()
            Button("Scan Again") { model.scan() }.disabled(model.isScanning)
        }
        .menuIndicator(.hidden)
        .help("Choose which photos to compare")
        .disabled(model.isDeleting)
    }
}

/// Which photos to compare, for the toolbar and the menu bar.
struct FilterOptions: View {
    @Bindable var model: LibraryModel

    var body: some View {
        Picker("Photos", selection: $model.range) {
            ForEach(ScanRange.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.inline)
        Picker("Matching", selection: $model.similarity) {
            ForEach(Similarity.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.inline)
        Toggle("Include Screenshots and Documents", isOn: $model.includeDocuments)
    }
}

private struct DateSectionView: View {
    let model: LibraryModel
    let section: DateSection

    var body: some View {
        DisclosureGroup(isExpanded: Binding(
            get: { model.expanded.contains(section.id) },
            set: { if $0 { model.expanded.insert(section.id) } else { model.expanded.remove(section.id) } }
        )) {
            if section.id.level == .place {
                ForEach(section.groups, id: \.sidebarItem) { GroupRow(group: $0, model: model) }
            } else {
                ForEach(section.children, id: \.sidebarItem) { DateSectionView(model: model, section: $0) }
            }
        } label: {
            HStack {
                Label(title, systemImage: icon)
                    .fontWeight(section.id.level == .year ? .semibold : .regular)
                    .lineLimit(1)
                    .help(title)
                Spacer()
                Text("\(section.groups.count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityLabel(counted(section.groups.count, "group"))
            }
        }
    }

    private var title: String {
        let start = section.id.start
        return switch section.id.level {
        case .year: start.formatted(.dateTime.year())
        case .month: start.formatted(.dateTime.month(.wide))
        case .day: start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        case .place: section.name ?? ""
        }
    }

    private var icon: String {
        switch section.id.level {
        case .year: "square.stack"
        case .month: "calendar"
        // A calendar page with the day's number on it.
        case .day: "\(Calendar.current.component(.day, from: section.id.start)).calendar"
        case .place: section.groups[0].cell == nil ? "mappin.slash" : "mappin.and.ellipse"
        }
    }
}

private struct GroupRow: View {
    let group: ShotGroup
    let model: LibraryModel

    var body: some View {
        HStack(spacing: 10) {
            ShotImage(id: group.bestID, maxPixels: 160, model: model, fill: true)
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 8))
                .overlay(alignment: .bottomTrailing) {
                    if group.isApproved {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette).foregroundStyle(.white, .green)
                            .padding(3)
                            .accessibilityLabel("Approved")
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(group.shots[0].info.date, format: .dateTime.hour().minute())
                Text(group.summary)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

// The list needs its rows identified by the same type as its selection.
private extension DateSection { var sidebarItem: SidebarItem { .section(id) } }
private extension ShotGroup { var sidebarItem: SidebarItem { .group(id) } }
