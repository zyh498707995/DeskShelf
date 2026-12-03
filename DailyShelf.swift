import AppKit

// A live view of Codex output folders. Never moves a workspace or deletes old days.
enum DailyShelf {
    static func day(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func nextMidnight(after date: Date = Date(), calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))!
    }
    static func directory(root: URL, date: Date = Date(), calendar: Calendar = .current) -> URL {
        root.appendingPathComponent(day(date, calendar: calendar), isDirectory: true)
    }
    static func children(_ directory: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    static func isDirectory(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink != true
    }
    static func sourceDirectories(root: URL, date: Date = Date()) -> [URL] {
        let today = directory(root: root, date: date)
        return children(today).filter(isDirectory).map { $0.appendingPathComponent("outputs", isDirectory: true) }.filter(isDirectory)
    }
    static func urls(root: URL, allTasks: Bool, date: Date = Date()) -> [URL] {
        let today = directory(root: root, date: date)
        if allTasks { return children(today) }
        let outputs = sourceDirectories(root: root, date: date).flatMap(children)
        let inbox = today.appendingPathComponent("每日收纳", isDirectory: true)
        return outputs + children(inbox)
    }
    static func watchDirectories(root: URL, date: Date = Date()) -> [URL] {
        let today = directory(root: root, date: date)
        return [root, today, today.appendingPathComponent("每日收纳", isDirectory: true)] + children(today).filter(isDirectory) + sourceDirectories(root: root, date: date)
    }
}
