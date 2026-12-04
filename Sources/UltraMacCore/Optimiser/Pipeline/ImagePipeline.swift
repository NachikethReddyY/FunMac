import Foundation

/// Runs one automation's steps on one file, then replaces the original.
///
/// Every step writes to a hidden temp file beside the original, so a crash never leaves a half-written
/// image, and the watcher ignores dotfiles. The original is replaced only after every step succeeds.
/// No backup is kept (decision D3): the original is gone once the result is in place.
///
/// It holds no mutable state and every run uses its own temp files, so runs can happen in parallel.
/// The work blocks its thread: call it off the main thread.
public struct ImagePipeline: Sendable {
    private let router: EngineRouter
    private var fileManager: FileManager { .default }

    public init(router: EngineRouter) {
        self.router = router
    }

    /// Processes `file` and returns the ledger record for it. Never throws: failures become `.failed` records.
    public func process(file: URL, facts: FileFacts, folder: FolderRule, automation: Automation) -> SavingsRecord {
        run(file: file, facts: facts, folder: folder, automation: automation).record
    }

    /// As `process`, and also says where the file ended up: a conversion writes a new name.
    func run(file: URL, facts: FileFacts, folder: FolderRule, automation: Automation) -> (record: SavingsRecord, output: URL) {
        let started = ContinuousClock.now
        let original = FileSignature(path: file.path)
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
                detail: detail,
                durationSeconds: Self.seconds(since: started)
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
                return (record(.keptLarger, bytesAfter: bytesAfter, outputKind: finalKind), file)
            }

            // Both before the file takes its final name, so no watcher ever sees it half-described.
            XattrCopy.copyAll(from: file, to: current)
            FileFactsReader.setMarker(current)

            // Someone saved over the file while it was being worked on: their version wins.
            if FileSignature(path: file.path) != original {
                removeAll(temps)
                return (record(.failed, bytesAfter: bytesBefore, outputKind: facts.kind,
                               detail: "The file changed while it was being optimised"), file)
            }

            let target: URL
            if converted {
                target = try moveBeside(current, original: file, kind: finalKind)
                try fileManager.removeItem(at: file)
            } else {
                target = file
                _ = try fileManager.replaceItemAt(file, withItemAt: current)
            }
            temps.removeAll { $0 == current }
            removeAll(temps)
            FileFactsReader.setMarker(target)
            return (record(.replaced, bytesAfter: fileSize(target), outputKind: finalKind), target)
        } catch {
            removeAll(temps)
            return (record(.failed, bytesAfter: bytesBefore, outputKind: facts.kind, detail: String(describing: error)), file)
        }
    }

    private static func seconds(since start: ContinuousClock.Instant) -> Double {
        let elapsed = (ContinuousClock.now - start).components
        return Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
    }

    /// Moves a conversion into place. Another run may take the chosen name between the check and the
    /// move (the move never overwrites), so a taken name is chosen again.
    private func moveBeside(_ temp: URL, original: URL, kind: ImageKind) throws -> URL {
        var attempts = 0
        while true {
            let target = uniqueSibling(of: original, kind: kind)
            do {
                try fileManager.moveItem(at: temp, to: target)
                return target
            } catch CocoaError.fileWriteFileExists where attempts < 20 {
                attempts += 1
            }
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
