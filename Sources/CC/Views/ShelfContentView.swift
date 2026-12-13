import SwiftUI

@MainActor
struct ShelfContentView: View {
    @ObservedObject var model: ShelfSession
    private var store: ShelfStore { model.store }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 6),
                        count: store.showsIcons ? ShelfLayout.iconColumns : 1), spacing: 0
                ) {
                    ForEach(model.visible) { item in
                        ShelfItemRow(item: item, model: model, icons: store.showsIcons)
                            .frame(height: store.showsIcons ? ShelfLayout.iconRowHeight : ShelfLayout.rowHeight)
                            .id(item.id)
                    }
                }
                .padding(.vertical, ShelfLayout.listVerticalPadding)
                .padding(.horizontal, 9)
            }
            .onChange(of: model.revealID) { _, id in
                if let id { reader.scrollTo(id, anchor: .top) }
            }
        }
        .accessibilityLabel("Shelf items, newest first")
    }
}
