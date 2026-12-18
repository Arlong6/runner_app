import SwiftUI

/// 日曆紙樣式的日期方塊：上方品牌色帶寫月份，中間大字日期，下方星期或天數。
struct DateTileView: View {
    let tile: DateTile
    var size: CGFloat = 56
    var dimmed = false

    var body: some View {
        VStack(spacing: 0) {
            Text(tile.month)
                .font(.system(size: size * 0.2, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, size * 0.04)
                .background(dimmed ? Color.secondary : Color.brand)
            Text(tile.day)
                .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                .foregroundStyle(dimmed ? Color.secondary : Color.primary)
                .padding(.top, size * 0.02)
            Text(tile.weekday)
                .font(.system(size: size * 0.18, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.bottom, size * 0.06)
        }
        .frame(width: size)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
                .strokeBorder(Color(.separator), lineWidth: 0.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tile.month)\(tile.day)日，\(tile.weekday)")
    }
}

extension Color {
    /// 品牌橘（與 App 圖示同色系），定義在 Assets 的 AccentColor。
    static let brand = Color("AccentColor")
}
