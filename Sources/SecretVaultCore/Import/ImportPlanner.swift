import Foundation

public enum ImportStatus: Equatable, Sendable {
    case new                  // not present in this vault
    case identical            // byte-identical to the local item — nothing to do
    case conflict             // differs from the local item — needs a decision
}

public enum ConflictResolution: Equatable, Sendable {
    case keepLocal
    case useImported
    case keepBoth             // imported copy is added under a new identifier
}

public struct ImportItem: Identifiable, Equatable, Sendable {
    public var id: RecordID { incoming.id }
    public let incoming: VaultRecord
    public let local: VaultRecord?
    public let status: ImportStatus

    /// Hints only. Revision numbers from different devices are not comparable proof of recency.
    public var hints: [String] {
        guard status == .conflict, let local else { return [] }
        var h: [String] = []
        if incoming.isTrashed && !local.isTrashed { h.append("Deleted in the backup, active here") }
        if !incoming.isTrashed && local.isTrashed { h.append("Active in the backup, in Trash here") }
        if incoming.kind != local.kind { h.append("Different item types") }
        if incoming.title != local.title { h.append("Titles differ") }
        if incoming.payload != local.payload { h.append("Secret content differs") }
        if incoming.notes != local.notes || incoming.tags != local.tags || incoming.customFields != local.customFields {
            h.append("Notes, tags or custom fields differ")
        }
        if incoming.revision > local.revision { h.append("Backup copy has a higher revision") }
        if incoming.revision < local.revision { h.append("This device's copy has a higher revision") }
        return h
    }
}

public struct ImportPlan: Sendable {
    public let snapshot: BackupSnapshot
    public let items: [ImportItem]
    public let localOnlyCount: Int          // items here that the backup doesn't contain (left untouched)

    public var newItems: [ImportItem] { items.filter { $0.status == .new } }
    public var identicalItems: [ImportItem] { items.filter { $0.status == .identical } }
    public var conflicts: [ImportItem] { items.filter { $0.status == .conflict } }
}

public enum ImportPlanner {
    /// Computes the plan without modifying anything.
    public static func plan(snapshot: BackupSnapshot, local: [RecordID: VaultRecord]) -> ImportPlan {
        var items: [ImportItem] = []
        let incomingIDs = Set(snapshot.records.map(\.id))
        for r in snapshot.records {
            if let l = local[r.id] {
                // Compare canonical encodings (byte-exact), not Swift String equality, which
                // would treat differently-normalised Unicode as equal.
                let same = RecordCodec.encodeBytes(l) == RecordCodec.encodeBytes(r)
                items.append(ImportItem(incoming: r, local: l, status: same ? .identical : .conflict))
            } else {
                items.append(ImportItem(incoming: r, local: nil, status: .new))
            }
        }
        let localOnly = local.keys.filter { !incomingIDs.contains($0) }.count
        return ImportPlan(snapshot: snapshot, items: items, localOnlyCount: localOnly)
    }

    /// Turns a plan plus decisions into the records to save. Throws if any conflict is undecided.
    public static func changes(for plan: ImportPlan, resolutions: [RecordID: ConflictResolution],
                               now: Int64 = Clock.nowMillis()) throws -> [VaultRecord] {
        var upserts: [VaultRecord] = []
        for item in plan.items {
            switch item.status {
            case .identical:
                continue
            case .new:
                upserts.append(item.incoming)
            case .conflict:
                guard let decision = resolutions[item.id], let local = item.local else {
                    throw VaultError.importConflictUnresolved
                }
                switch decision {
                case .keepLocal:
                    continue
                case .useImported:
                    var r = item.incoming
                    r.revision = max(local.revision, item.incoming.revision) + 1
                    r.updatedAt = max(now, r.createdAt)
                    upserts.append(r)
                case .keepBoth:
                    var copy = item.incoming
                    copy.id = try RecordID.random()
                    copy.title = Self.copyTitle(item.incoming.title)
                    copy.revision = 1
                    copy.createdAt = now
                    copy.updatedAt = now
                    copy.customFields = try copy.customFields.map {
                        CustomField(id: try RecordID.random(), label: $0.label, value: $0.value, concealed: $0.concealed)
                    }
                    upserts.append(copy)
                }
            }
        }
        return upserts
    }

    static func copyTitle(_ title: String) -> String {
        let suffix = " (imported)"
        let limit = RecordLimits.maxTitleBytes - suffix.utf8.count
        var t = title
        while t.utf8.count > limit { t.removeLast() }
        return t + suffix
    }
}
