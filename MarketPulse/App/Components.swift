import SwiftUI

/// One instrument in a list: name and code on the left, whatever the caller shows on the right.
struct ItemRow<Trailing: View>: View {
    let item: Item
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text("\(item.code) · \(item.kindName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .contentShape(.rect)
    }
}

/// Latest price and change, stacked the way quote lists show them.
struct PriceChange: View {
    let price: Double?
    let change: Double?

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(Format.number(price))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tone(change))
            Text(Format.percent(change))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(tone(change))
        }
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }
}

/// The colour a signal status reads in.
func signalColor(_ status: String?) -> Color {
    switch status {
    case "matched", "red": .rising
    case "green": .falling
    case "purple": .violet
    case "failed": .rising
    case "insufficient": .caution
    default: .secondary
    }
}

struct SectionCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct EmptyHint: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }
}
