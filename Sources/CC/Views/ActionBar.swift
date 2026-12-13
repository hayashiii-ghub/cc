import SwiftUI

@MainActor
struct ActionBar: View {
    @ObservedObject var model: ShelfSession
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 8) {
            if let request = model.store.pendingRemoval {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Clear all \(request.ids.count) items?").font(.headline)
                    Text("Original files stay in place.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 2)
                Button(action: model.store.cancelRemoval) {
                    Text("Cancel").glassControlLabel(width: 66)
                }
                Button(role: .destructive, action: model.store.confirmRemoval) {
                    Text("Clear All").foregroundStyle(.white)
                        .glassControlLabel(width: 74, tint: Color(red: 0.60, green: 0.06, blue: 0.10))
                }
                .disabled(model.store.isImporting || model.store.isExporting || model.store.storageError != nil)
            } else if !model.selected.isEmpty {
                Text(model.notice ?? "\(model.selected.count) selected")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.primary.opacity(0.75))
                Spacer(minLength: 4)
                Button {
                    model.copy()
                } label: {
                    HStack(spacing: 7) {
                        Text("Copy")
                        Text("⌘C").font(.system(size: 11)).foregroundStyle(.secondary)
                    }.glassControlLabel(width: 89)
                }.accessibilityLabel("Copy Selected")
                Button {
                    model.remove()
                } label: {
                    Text("Remove").foregroundStyle(
                        scheme == .dark
                            ? Color(red: 1, green: 0.53, blue: 0.51) : Color(red: 0.73, green: 0.09, blue: 0.08)
                    ).glassControlLabel(width: 81)
                }.disabled(model.busy).accessibilityLabel("Remove Selected")
            } else if !model.removed.isEmpty {
                Text("\(model.removed.count) removed").foregroundStyle(.secondary)
                Spacer()
                Button(action: model.undoRemoval) {
                    Label("Undo", systemImage: "arrow.uturn.backward").labelStyle(ShelfLabelStyle())
                        .glassControlLabel(width: 86)
                }.help("Undo removal (⌘Z)")
            } else if let text = model.notice {
                Text(text).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 13, weight: .medium)).buttonStyle(.plain)
        .padding(.leading, 16).padding(.trailing, 10)
    }
}
