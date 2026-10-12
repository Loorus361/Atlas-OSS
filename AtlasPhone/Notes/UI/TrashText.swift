import Foundation

enum TrashText {
    static func detail(_ note: LocalNote) -> String {
        guard let deleted = note.deletedAt else { return "" }
        return NoteDateFormat.deleted(deleted) + " · " + NoteDateFormat.daysLeft(deleted)
    }
}
