import Foundation

/// Runs one automation's steps on one file, then replaces the original.
///
/// Every step writes to a hidden temp file beside the original, so a crash never leaves a half-written
/// image, and the watcher ignores dotfiles. The original is replaced only after every step succeeds.
/// No backup is kept (decision D3): the original is gone once the result is in place.
public actor ImagePipeline {
    private let router: EngineRouter
    private let fileManager: FileManager

    public init(router: EngineRouter, fileManager: FileManager = .default) {
        self.router = router
        self.fileManager = fileManager
    }

    /// Processes `file` and returns the ledger record for it. Never throws: failures become `.failed` records.
    public func process(file: URL, facts: FileFacts, folder: FolderRule, automation: Automation) -> SavingsRecord {
        let folderURL = URL(fileURLWithPath: folder.folderPath)
        let bytesBefore = facts.bytes
        var temps: [URL] = []
        var engineIDs: [String] = []
        var current = file
        var currentKind = facts.kind
        var finalKind = facts.kind

        func record(_ outcome: Outcome, bytesAfter: Int64, outputKind: ImageKind, detail: String = "") -> SavingsRecord {
            SavingsRecord(
                fileName: file.lastPathComponent,
                folderPath: folder.folderPath,
                automationName: automation.name,
                steps: automation.steps,
                inputKind: facts.kind,
                outputKind: outputKind,
                bytesBefore: bytesBefore,
                bytesAfter: bytesAfter,
                engineID: engineIDs.isEmpty ? "none" : engineIDs.joined(separator: "+"),
                outcome: outcome,
                detail: detail
            )
        }

        do {
            for step in automation.steps {
                guard let engine = router.engine(for: step, on: currentKind) else {
                    throw EngineError("No engine can \(StepDSL.format([step])) a \(currentKind.rawValue) file")
                }
                let nextKind: ImageKind
                if case .convert(let format) = step { nextKind = format.imageKind } else { nextKind = currentKind }
                let temp = tempURL(beside: file, kind: nextKind)
                temps.append(temp)
                try engine.perform(step, input: current, output: temp)
                if !engineIDs.contains(engine.id) { engineIDs.append(engine.id) }
                current = temp
                currentKind = nextKind
            }
            finalKind = currentKind

            let bytesAfter = fileSize(current)
            let converted = finalKind != facts.kind
            // An optimise-only result that is not smaller is thrown away. A conversion the user asked for is kept.
            if !converted, bytesAfter >= bytesBefore {
                removeAll(temps)
                return record(.keptLarger, bytesAfter: bytesAfter, outputKind: finalKind)
            }

            let target = converted ? uniqueSibling(of: file, kind: finalKind) : file
            if converted {
                try fileManager.moveItem(at: current, to: target)
                try fileManager.removeItem(at: file)
            } else {
                _ = try fileManager.replaceItemAt(file, withItemAt: current)
            }
            temps.removeAll { $0 == current }
            removeAll(temps)
            FileFactsReader.setMarker(target)
            return record(.replaced, bytesAfter: fileSize(target), outputKind: finalKind)
        } catch {
            removeAll(temps)
            return record(.failed, bytesAfter: bytesBefore, outputKind: facts.kind, detail: String(describing: error))
        }
    }

    private func tempURL(beside file: URL, kind: ImageKind) -> URL {
        file.deletingLastPathComponent()
            .appendingPathComponent(".ultramac-\(UUID().uuidString).\(kind.fileExtension)")
    }

    /// `name.ext` beside the original, or `name 2.ext`, `name 3.ext`… when taken. Never overwrites.
    private func uniqueSibling(of file: URL, kind: ImageKind) -> URL {
        let folder = file.deletingLastPathComponent()
        let base = file.deletingPathExtension().lastPathComponent
        var candidate = folder.appendingPathComponent("\(base).\(kind.fileExtension)")
        var index = 2
        while fileManager.fileExists(atPath: candidate.path) && candidate != file {
            candidate = folder.appendingPathComponent("\(base) \(index).\(kind.fileExtension)")
            index += 1
        }
        return candidate
    }

    private func fileSize(_ url: URL) -> Int64 {
        Int64((try? fileManager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)??.int64Value ?? 0)
    }

    private func removeAll(_ urls: [URL]) {
        for url in urls { try? fileManager.removeItem(at: url) }
    }
}
