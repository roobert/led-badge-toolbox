import AppKit

private enum EventKind: String, CaseIterable {
    case connection = "Connection"
    case traffic = "ATT traffic"
    case firmware = "Firmware"
    case result = "Results"
    case error = "Errors"

    init(message: String) {
        if message.hasPrefix("FAIL") || message.hasPrefix("Error") { self = .error }
        else if message.hasPrefix("ATT ") { self = .traffic }
        else if message.hasPrefix("badge ") { self = .firmware }
        else if ["PASS", "Finished", "Stopped", "Trial"].contains(where: message.hasPrefix) { self = .result }
        else { self = .connection }
    }

    var color: NSColor {
        switch self {
        case .connection: .labelColor
        case .traffic: .secondaryLabelColor
        case .firmware: Self.teal
        case .result: Self.green
        case .error: Self.red
        }
    }

    private static let teal = adjusted(.systemTeal)
    private static let green = adjusted(.systemGreen)
    private static let red = adjusted(.systemRed)

    private static func adjusted(_ accent: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return accent.blended(withFraction: dark ? 0.15 : 0.4, of: dark ? .white : .black) ?? accent
        }
    }
}

// One private file per run. The filter only changes the view.
final class EventLog: NSObject, NSSearchFieldDelegate {
    let output = NSTextView()
    let search = NSSearchField()
    let category = NSPopUpButton()
    let follow = NSButton(title: "Pause scroll", target: nil, action: nil)
    let save = NSButton(title: "Save as…", target: nil, action: nil)
    let reveal = NSButton(title: "Show file", target: nil, action: nil)
    let counter = NSTextField(labelWithString: "0 events")
    private var file: FileHandle?
    private var url: URL?
    private var lines: [(text: String, kind: EventKind)] = []
    private var selectedKind: EventKind?
    private var query = ""
    private var visible = 0
    private var tracking = true
    private var origin = ProcessInfo.processInfo.systemUptime
    private let stamp = ISO8601DateFormatter()
    var errorHandler: (String) -> Void = { _ in }

    override init() {
        super.init()
        stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        category.addItems(withTitles: ["All events"] + EventKind.allCases.map(\.rawValue))
        category.target = self
        category.action = #selector(filter)
        search.placeholderString = "Search events"
        search.delegate = self
        follow.target = self
        follow.action = #selector(toggle)
        reveal.target = self
        reveal.action = #selector(showFile)
        save.target = self
        save.action = #selector(export)
        save.isEnabled = false
        reveal.isEnabled = false
        counter.textColor = .secondaryLabelColor
        counter.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        output.isEditable = false
        output.isSelectable = true
        output.isVerticallyResizable = true
        output.autoresizingMask = [.width]
        output.textContainerInset = NSSize(width: 8, height: 8)
        output.textContainer?.widthTracksTextView = true
        output.backgroundColor = .textBackgroundColor
    }

    func begin() throws {
        close()
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Badge Link Test")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent("test-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).log")
        try Data().write(to: path, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
        file = try FileHandle(forWritingTo: path)
        url = path
        reveal.isEnabled = true
        let scan = Array(lines.reversed().prefix(while: { $0.kind == .connection }).reversed())
        lines.removeAll()
        tracking = true
        follow.title = "Pause scroll"
        search.stringValue = ""
        category.selectItem(at: 0)
        save.isEnabled = false
        filter()
        for line in scan { append(line.text, kind: line.kind) }
        origin = ProcessInfo.processInfo.systemUptime
    }

    func close() {
        file?.closeFile()
        file = nil
    }

    private func append(_ text: String, kind: EventKind) {
        do { try file?.write(contentsOf: Data(text.utf8)) }
        catch {
            close()
            errorHandler("Log write failed · \(error.localizedDescription)")
        }
        lines.append((text, kind))
        save.isEnabled = true
        display(text, kind)
        updateCounter()
    }

    func record(_ message: String) {
        let elapsed = String(format: "%8.3f", ProcessInfo.processInfo.systemUptime - origin)
        append("\(stamp.string(from: Date()))  \(elapsed)  \(message)\n", kind: EventKind(message: message))
    }

    private func display(_ text: String, _ kind: EventKind) {
        if (selectedKind == nil || selectedKind == kind) &&
            (query.isEmpty || text.localizedCaseInsensitiveContains(query)) {
            output.textStorage?.append(NSAttributedString(string: text, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular), .foregroundColor: kind.color]))
            visible += 1
            if tracking { output.scrollToEndOfDocument(nil) }
        }
    }

    private func updateCounter() {
        counter.stringValue = "\(visible) of \(lines.count) events"
    }

    func controlTextDidChange(_ obj: Notification) { filter() }

    @objc private func filter() {
        selectedKind = category.titleOfSelectedItem.flatMap(EventKind.init(rawValue:))
        query = search.stringValue
        visible = 0
        output.string = ""
        let previous = tracking
        tracking = false
        output.textStorage?.beginEditing()
        for line in lines { display(line.text, line.kind) }
        output.textStorage?.endEditing()
        updateCounter()
        tracking = previous
        if tracking { output.scrollToEndOfDocument(nil) }
    }

    @objc private func toggle() {
        tracking.toggle()
        follow.title = tracking ? "Pause scroll" : "Follow log"
        if tracking { output.scrollToEndOfDocument(nil) }
    }

    @objc private func showFile() {
        if let url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    @objc private func export() {
        guard let window = output.window else { return }
        let save = NSSavePanel()
        save.nameFieldStringValue = url?.lastPathComponent ?? "badge-link.log"
        save.beginSheetModal(for: window) { response in
            guard response == .OK, let file = save.url, file != self.url else { return }
            do { try self.lines.map(\.text).joined().write(to: file, atomically: true, encoding: .utf8) }
            catch { self.errorHandler("Cannot save · \(error.localizedDescription)") }
        }
    }
}
