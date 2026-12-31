import CullioCore
import SwiftUI

/// Groups by year, month and day, with the time slider above them.
struct SidebarView: View {
    @Bindable var model: LibraryModel

    var body: some View {
        List(selection: Binding(
            get: { model.selection },
            // Collapsing a section clears the list's selection; keep showing the group.
            set: { if let id = $0 { model.selection = id } }
        )) {
            ForEach(DateSection.years(of: model.groups)) { DateSectionView(model: model, section: $0) }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Taken within")
                    Spacer()
                    Text("\(Int(model.window / 60)) min").monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: $model.window, in: 60...900, step: 60) { Text("Taken within") }
                    .labelsHidden()
                    .accessibilityValue("\(Int(model.window / 60)) minutes")
            }
            .help("The longest pause between two photos of the same group")
            .disabled(model.isDeleting)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom) {
            Group {
                if case .scanning(let done, let total) = model.phase {
                    HStack {
                        ProgressView(value: total > 0 ? Double(done) / Double(total) : nil)
                        Button("Cancel") { model.cancelScan() }.controlSize(.small)
                    }
                } else {
                    Text("\(model.groups.count) groups in \(model.photoCount) photos."
                        + (model.skippedCount == 0 ? "" : " \(model.skippedCount) couldn't be read."))
                }
            }
            .font(.caption).foregroundStyle(.secondary).padding(8)
        }
    }
}

private struct DateSectionView: View {
    let model: LibraryModel
    let section: DateSection

    var body: some View {
        DisclosureGroup(isExpanded: Binding(
            get: { !model.collapsed.contains(section.id) },
            set: { if $0 { model.collapsed.remove(section.id) } else { model.collapsed.insert(section.id) } }
        )) {
            if section.id.level == .day {
                ForEach(section.groups) { GroupRow(group: $0, source: model.source) }
            } else {
                ForEach(section.children) { DateSectionView(model: model, section: $0) }
            }
        } label: {
            HStack {
                Text(section.id.start, format: format).fontWeight(section.id.level == .year ? .semibold : .regular)
                Spacer()
                Text("\(section.groups.count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityLabel("\(section.groups.count) groups")
            }
        }
    }

    private var format: Date.FormatStyle {
        switch section.id.level {
        case .year: .dateTime.year()
        case .month: .dateTime.month(.wide)
        case .day: .dateTime.weekday(.abbreviated).day().month(.abbreviated)
        }
    }
}

private struct GroupRow: View {
    let group: ShotGroup
    let source: any PhotoSource

    var body: some View {
        HStack(spacing: 10) {
            ShotImage(id: group.bestID, maxPixels: 160, source: source, fill: true)
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(group.shots[0].info.date, format: .dateTime.hour().minute())
                Text("\(group.shots.count) shots, delete \(group.rejects.count)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if group.isApproved {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Approved")
            }
        }
        .padding(.vertical, 2)
    }
}
