import SwiftUI

@MainActor
struct ShelfItemRow: View {
    let item: ShelfItem
    @ObservedObject var model: ShelfSession
    let icons: Bool
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("cc.sourceIcons") private var showSources = true
    private var material: ShelfItem { model.material(for: item) }
    private var unread: Bool { model.tab == .shelf && model.store.unreadRowIDs.contains(item.shelfRowID) }
    private var active: Bool { model.focused?.id == item.id }
    private var marked: Int? {
        if model.composer.picking { return model.composer.draft.items.firstIndex { $0.id == material.id } }
        return model.multiple || model.order.count > 1 ? model.order.firstIndex(of: item.id) : nil
    }

    private var heading: String {
        if let ref = item.handoff?.id, let header = model.store.items.first(where: { $0.id == ref }) {
            return header.title
        }
        return item.displayTitle
    }

    var body: some View {
        Group {
            if icons {
                VStack(spacing: 4) {
                    thumb(48)
                    title.multilineTextAlignment(.center).lineLimit(2)
                }.padding(.horizontal, 5).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topTrailing) {
                        if let marked { number(marked + 1).padding(5) }
                        else if unread { unreadDot.padding(8) }
                    }
            } else if model.expanded && model.tab != .shelf {
                HStack(alignment: .top, spacing: 8) {
                    leadingIcon
                    ExpandedClip(item: item, pinned: pinned)
                }
                .padding(9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .bottom) {
                    if !active { Divider().padding(.horizontal, 9) }
                }
            } else {
                HStack(spacing: 9) {
                    leadingIcon
                    if model.tab != .shelf && (item.kind == .image || item.clipColor != nil) {
                        thumb(31)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        title.lineLimit(model.expanded ? 2 : 1)
                        if model.tab == .shelf, let subtitle = ShelfItemAppearance(item: material).visibleSubtitle {
                            Text(verbatim: subtitle)
                                .font(ShelfType.metadata).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if pinned {
                        Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    if unread { unreadDot }
                    Text(material.createdAt, style: .time)
                        .font(ShelfType.metadata).monospacedDigit()
                        .foregroundStyle(.secondary).fixedSize()
                }
                .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .shelfRowBackground(active: active, hover: hover, marked: marked != nil)
        .overlay {
            if active && (model.composer.picking || model.multiple || model.order.count > 1) {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.ccAccent, lineWidth: 1.5).allowsHitTesting(false)
            }
        }
        .opacity(model.draggedItems.contains { $0.id == material.id } ? 0.54 : 1)
        .padding(.vertical, 1.5)
        .overlay {
            ShelfItemsDragSource(item: item, session: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onHover { value in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { hover = value }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heading)
        .accessibilityAddTraits(active || marked != nil ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction { model.click(item) }
        .accessibilityValue(unread ? "未読" : "")
        .accessibilityAction(named: "コピー") { model.copy([material]) }
    }

    private var unreadDot: some View {
        Circle().fill(Color.ccAccent).frame(width: 6, height: 6)
    }

    private var pinned: Bool { model.tab != .pins && model.library.pin(for: material) != nil }

    @ViewBuilder private var leadingIcon: some View {
        if let marked {
            number(marked + 1)
        } else if model.tab == .shelf {
            thumb(39)
        } else if hover || model.multiple || model.composer.picking {
            Image(systemName: "circle").font(.system(size: 17)).foregroundStyle(.secondary)
                .frame(width: 21)
        } else if model.expanded, let color = item.clipColor {
            Circle().fill(color.swatch).frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(.primary.opacity(0.15))).frame(width: 21)
        } else {
            SourceIcon(item: item, showApp: showSources)
        }
    }

    private func number(_ value: Int) -> some View {
        Text("\(value)").font(.system(size: 10, weight: .bold))
            .foregroundStyle(Color.ccOnAccent).frame(width: 21, height: 21).background(Color.ccAccent, in: Circle())
    }

    private var title: some View {
        Text(verbatim: heading).font(icons ? ShelfType.note.weight(.medium) : ShelfType.action)
            .truncationMode(item.handoff != nil || material.kind == .text ? .tail : .middle)
    }

    private func thumb(_ size: CGFloat) -> some View {
        ShelfItemPreview(item: material, size: size)
            .scaleEffect(hover && !reduceMotion ? 1.1 : 1).offset(y: hover && !reduceMotion ? -1.5 : 0)
    }
}

private struct ExpandedClip: View {
    let item: ShelfItem
    let pinned: Bool
    @State private var dimensions: String?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 4) {
                    if pinned { Image(systemName: "pin.fill").font(.caption2) }
                    Text(item.createdAt, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                }
                if let dimensions {
                    Text(verbatim: dimensions).font(ShelfType.metadata)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .font(ShelfType.note).monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .image:
            ShelfItemPreview(item: item, size: 300, fitsAvailableSpace: true)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .task(id: item.id) {
                    let pixels = await Task.detached(priority: .utility) { [item] in ClipImage.dimensions(item) }.value
                    if let pixels, !Task.isCancelled { dimensions = "\(pixels.width) × \(pixels.height)" }
                }
        case .text, .link:
            let text = item.text ?? item.url?.absoluteString.removingPercentEncoding ?? item.displayTitle
            Text(verbatim: String(text.prefix(600)))
                .font(.system(size: 14, weight: .medium)).lineSpacing(3).lineLimit(6)
        case .file, .folder:
            VStack(alignment: .leading, spacing: 6) {
                ShelfItemPreview(item: item, size: 78)
                Text(verbatim: item.displayTitle).font(ShelfType.action).lineLimit(2).truncationMode(.middle)
            }
        }
    }
}

struct SourceIcon: View {
    let item: ShelfItem
    let showApp: Bool
    var body: some View {
        Group {
            if showApp, item.originApp == ShelfTransfer.sourceID {
                ShelfWordmark(width: 20)
            } else if showApp, let app = item.originApp,
                      let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
            } else if item.kind == .text {
                ShelfIllustration.document.frame(width: 19, height: 19)
            } else {
                Image(systemName: item.kind.systemImage).foregroundStyle(.secondary)
            }
        }.frame(width: 21, height: 21).accessibilityHidden(true)
    }
}
