import SwiftUI

@MainActor
struct ShelfItemRow: View {
    let item: ShelfItem
    @ObservedObject var model: ShelfSession
    let icons: Bool
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var selected: Bool { model.selected.contains(item.id) }
    private var appearance: ShelfItemAppearance { ShelfItemAppearance(item: item) }
    private var detail: String {
        if let value = appearance.visibleSubtitle { return value == "Link · /" ? "Link" : value }
        if item.kind == .folder { return "Folder" }
        return item.url?.pathExtension.uppercased() ?? "File"
    }

    var body: some View {
        Group {
            if icons {
                VStack(spacing: 4) {
                    preview
                    title.multilineTextAlignment(.center).lineLimit(2)
                }
                .padding(.horizontal, 5).frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) { indicator.padding(6) }
            } else {
                HStack(spacing: 10) {
                    preview
                    VStack(alignment: .leading, spacing: 2) {
                        title.lineLimit(1)
                        Text(verbatim: detail).font(.system(size: 11)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    indicator
                }
                .padding(.horizontal, 9).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(
            selected ? Color.blue.opacity(hover ? 0.22 : 0.15) : Color.primary.opacity(hover ? 0.085 : 0),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay {
            ShelfItemsDragSource(item: item, session: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onHover { value in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { hover = value }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(appearance.title)
        .accessibilityValue(selected ? "Selected" : detail)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction { model.toggle(item.id) }
        .accessibilityAction(named: "Copy") { model.copy([item]) }
        .accessibilityAction(named: "Remove") { model.remove([item.id]) }
        .padding(.vertical, 1.5)
    }

    private var indicator: some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(selected ? Color.blue : Color.secondary.opacity(hover ? 0.95 : 0.65))
    }

    private var title: some View {
        Text(verbatim: appearance.title).font(.system(size: icons ? 12 : 13, weight: .medium))
            .truncationMode(item.kind == .text ? .tail : .middle)
    }

    private var preview: some View {
        ShelfItemPreview(item: item, size: icons ? 47 : 34)
            .scaleEffect(hover && !reduceMotion ? 1.12 : 1).offset(y: hover && !reduceMotion ? -2 : 0)
    }
}
