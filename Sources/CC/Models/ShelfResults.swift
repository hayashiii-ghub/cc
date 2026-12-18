import Foundation

struct ShelfResults {
    private(set) var rows: [ShelfItem] = []
    private var indexByID: [UUID: Int] = [:]
    private var groups: [UUID: [ShelfItem]] = [:]
    private var representative: [UUID: UUID] = [:]
    private var filtered = false

    init() {}

    init(_ items: [ShelfItem], search: ShelfSearch, groupingRequests: Bool) {
        filtered = search != ShelfSearch()
        if groupingRequests {
            for item in items {
                if let id = item.handoff?.id { groups[id, default: []].append(item) }
            }
        }
        for match in search.results(in: items) {
            var row = match
            if groupingRequests, let tag = match.handoff {
                guard representative[tag.id] == nil else { continue }
                // Show the request title until there is a reply. Searches show the actual match.
                if tag.role == .input, !filtered, let header = header(for: match) {
                    row = header
                }
                representative[tag.id] = row.id
            }
            indexByID[row.id] = rows.count
            rows.append(row)
        }
    }

    func row(_ id: UUID) -> ShelfItem? {
        indexByID[id].map { rows[$0] }
    }

    func currentID(for previous: ShelfItem) -> UUID? {
        if indexByID[previous.id] != nil { return previous.id }
        return representative[previous.shelfRowID]
    }

    func group(for row: ShelfItem) -> [ShelfItem] {
        guard let id = row.handoff?.id else { return [] }
        return groups[id] ?? []
    }

    func header(for row: ShelfItem) -> ShelfItem? {
        group(for: row).first { $0.handoff?.role == .request }
    }

    func material(for row: ShelfItem, variant: UUID?) -> ShelfItem {
        guard let tag = row.handoff else { return row }
        let members = group(for: row)
        if let variant, let item = members.first(where: { $0.id == variant && $0.handoff?.role != .request }) {
            return item
        }
        guard tag.role == .request, !filtered else { return row }
        return members.first { $0.handoff?.role == .input } ?? row
    }
}
