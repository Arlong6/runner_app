import SwiftUI

/// 列表頂部的地區、距離篩選。
struct FilterBar: View {
    @Binding var filter: RaceFilter
    let regions: [String]

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("地區", selection: $filter.region) {
                    Text("全部地區").tag(String?.none)
                    ForEach(regions, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            } label: {
                chip(filter.region ?? "地區", active: filter.region != nil)
            }
            Menu {
                Picker("距離", selection: $filter.distance) {
                    Text("全部距離").tag(DistanceGroup?.none)
                    ForEach(DistanceGroup.ordered, id: \.self) { Text($0.label).tag(DistanceGroup?.some($0)) }
                }
            } label: {
                chip(filter.distance?.label ?? "距離", active: filter.distance != nil)
            }
            Button {
                filter.hideClosed.toggle()
            } label: {
                chip("含已截止", active: !filter.hideClosed, showsChevron: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(filter.hideClosed ? "顯示已截止的賽事" : "隱藏已截止的賽事")
            if filter.isActive {
                Button("清除") { filter = RaceFilter() }
                    .font(.subheadline)
            }
            Spacer(minLength: 0)
        }
    }

    private func chip(_ title: String, active: Bool, showsChevron: Bool = true) -> some View {
        HStack(spacing: 4) {
            Text(title)
            if showsChevron {
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
        }
        .font(.subheadline.weight(active ? .semibold : .regular))
        .foregroundStyle(active ? Color.accentColor : Color.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(active ? Color.accentColor.opacity(0.15) : Color(.secondarySystemFill), in: Capsule())
    }
}
