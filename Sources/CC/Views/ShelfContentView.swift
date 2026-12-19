import SwiftUI

@MainActor
struct ShelfContentView: View {
    @ObservedObject var model: ShelfSession

    var body: some View {
        ScrollViewReader { reader in
            PanelScrollView {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 6),
                        count: model.showsIcons ? ShelfLayout.iconColumns : 1), spacing: 0
                ) {
                    ForEach(model.visible) { item in
                        ShelfItemRow(item: item, model: model, icons: model.showsIcons)
                            .frame(height: model.rowHeight)
                            .id(item.id)
                    }
                }
                .padding(.vertical, ShelfLayout.listVerticalPadding)
                .padding(.horizontal, 6)
            }
            .onChange(of: model.revealID) { _, id in
                if let id { reader.scrollTo(id) }
            }
            .onChange(of: model.expanded) { _, _ in
                if let item = model.selection.first { reader.scrollTo(item.id, anchor: .center) }
            }
        }
        .accessibilityLabel("一覧、新しい順")
    }
}
