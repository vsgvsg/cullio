import CullioCore
import SwiftUI

/// Every group in the selected year, month, day or place.
struct OverviewView: View {
    let model: LibraryModel
    let section: DateSection

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16)], spacing: 20) {
                ForEach(section.groups.sorted { $0.shots[0].info.date < $1.shots[0].info.date }) { group in
                    Button { model.selection = .group(group.id) } label: { card(group) }
                        .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
    }

    private func card(_ group: ShotGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { ShotImage(id: group.bestID, maxPixels: 480, source: model.source, fill: true) }
                .clipShape(.rect(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    if group.isApproved {
                        Image(systemName: "checkmark").font(.caption.bold()).padding(7)
                            .glassEffect(.regular.tint(.green), in: .circle)
                            .padding(8)
                            .accessibilityLabel("Approved")
                    }
                }
            Text(group.shots[0].info.date, format: isLong ? .dateTime.day().month().hour().minute() : .dateTime.hour().minute())
                .fontWeight(.medium)
            Text("\(group.shots.count) shots, delete \(group.rejects.count)").font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(.rect)
    }

    private var isLong: Bool { section.id.level == .year || section.id.level == .month }
}
