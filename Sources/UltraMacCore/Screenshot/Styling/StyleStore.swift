import Foundation
import Observation

/// The saved styles, the one applied to new captures and the export settings.
@MainActor
@Observable
public final class StyleStore {
    public nonisolated static let stylesKey = "funmac.screenshot.styles"
    public nonisolated static let autoStyleKey = "funmac.screenshot.autoStyleID"
    public nonisolated static let exportOptionsKey = "funmac.screenshot.exportOptions"

    @ObservationIgnored private let defaults: UserDefaults

    /// The built-in styles until something is saved.
    public private(set) var styles: [ShotStyle]
    private var autoStyleID: UUID?

    public var exportOptions: ExportOptions {
        didSet { defaults.set(try? JSONEncoder().encode(exportOptions), forKey: Self.exportOptionsKey) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        styles = Self.load(defaults: defaults)
        autoStyleID = Self.loadAutoStyleID(defaults: defaults)
        exportOptions = defaults.data(forKey: Self.exportOptionsKey)
            .flatMap { try? JSONDecoder().decode(ExportOptions.self, from: $0) } ?? ExportOptions()
    }

    /// The saved styles, or the built-ins when there are none or they cannot be read.
    public nonisolated static func load(defaults: UserDefaults = .standard) -> [ShotStyle] {
        guard let data = defaults.data(forKey: stylesKey),
              let styles = try? JSONDecoder().decode([ShotStyle].self, from: data) else {
            return ShotStyle.builtIns
        }
        return styles
    }

    public nonisolated static func loadAutoStyleID(defaults: UserDefaults = .standard) -> UUID? {
        defaults.string(forKey: autoStyleKey).flatMap(UUID.init(uuidString:))
    }

    /// The style applied to every capture, if one is chosen.
    public var autoStyle: ShotStyle? {
        styles.first { $0.id == autoStyleID }
    }

    /// Chooses the style applied to every capture. Nil, or an unknown ID, turns it off.
    public func setAutoStyle(_ id: UUID?) {
        autoStyleID = styles.contains { $0.id == id } ? id : nil
        if let autoStyleID {
            defaults.set(autoStyleID.uuidString, forKey: Self.autoStyleKey)
        } else {
            defaults.removeObject(forKey: Self.autoStyleKey)
        }
    }

    public func style(named name: String) -> ShotStyle? {
        styles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Adds a copy of `style`, with a new ID or name if either is taken.
    @discardableResult
    public func add(_ style: ShotStyle) -> ShotStyle {
        var added = style
        if styles.contains(where: { $0.id == added.id }) { added.id = UUID() }
        added.name = freeName(added.name, for: added.id)
        styles.append(added)
        save()
        return added
    }

    public func update(_ style: ShotStyle) {
        guard let index = styles.firstIndex(where: { $0.id == style.id }) else { return }
        var updated = style
        updated.name = freeName(updated.name, for: updated.id)
        styles[index] = updated
        save()
    }

    /// Renames a style. A blank name changes nothing.
    public func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = styles.firstIndex(where: { $0.id == id }) else { return }
        styles[index].name = freeName(trimmed, for: id)
        save()
    }

    public func remove(_ id: UUID) {
        styles.removeAll { $0.id == id }
        if autoStyleID == id { setAutoStyle(nil) }
        save()
    }

    /// Names are how the command line picks a style, so they stay unique.
    private func freeName(_ name: String, for id: UUID) -> String {
        var candidate = name
        var number = 2
        while let other = style(named: candidate), other.id != id {
            candidate = "\(name) \(number)"
            number += 1
        }
        return candidate
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(styles), forKey: Self.stylesKey)
    }
}
