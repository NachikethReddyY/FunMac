import Foundation

public struct StepDSLError: Error, Equatable, CustomStringConvertible, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

/// Reads and writes the compact textual form of a step list used in the UI.
public enum StepDSL {
    /// Canonical text, e.g. `convert png | optimise near-lossless | downscale 2048 | strip`.
    public static func format(_ steps: [Step]) -> String {
        steps.map { step in
            switch step {
            case .convert(let format): "convert \(format.rawValue)"
            case .optimise(let quality): "optimise \(quality == .smaller ? "smaller" : "near-lossless")"
            case .downscale(let maxLongEdge): "downscale \(maxLongEdge)"
            case .stripMetadata: "strip"
            }
        }.joined(separator: " | ")
    }

    public static func parse(_ text: String) -> Result<[Step], StepDSLError> {
        let parts = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "|" })
        if parts.count == 1, parts[0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .success([])
        }

        var steps: [Step] = []
        for part in parts {
            let tokens = part.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard let verb = tokens.first else {
                return .failure(StepDSLError("Empty step between \"|\" separators"))
            }
            let name = verb.lowercased()

            func extraArgument(at index: Int) -> StepDSLError? {
                tokens.count > index
                    ? StepDSLError("Unexpected argument \"\(tokens[index])\" for \"\(verb)\"")
                    : nil
            }

            switch name {
            case "convert":
                guard tokens.count >= 2 else {
                    return .failure(StepDSLError("Missing format after \"\(verb)\""))
                }
                if let error = extraArgument(at: 2) { return .failure(error) }
                guard let format = OutputFormat(rawValue: tokens[1].lowercased()) else {
                    return .failure(StepDSLError("Unknown format \"\(tokens[1])\""))
                }
                steps.append(.convert(format))
            case "optimise":
                if let error = extraArgument(at: 2) { return .failure(error) }
                if tokens.count == 1 {
                    steps.append(.optimise(.nearLossless))
                } else {
                    switch tokens[1].lowercased() {
                    case "near-lossless": steps.append(.optimise(.nearLossless))
                    case "smaller": steps.append(.optimise(.smaller))
                    default:
                        return .failure(StepDSLError("Unknown quality \"\(tokens[1])\""))
                    }
                }
            case "downscale":
                guard tokens.count >= 2 else {
                    return .failure(StepDSLError("Missing downscale value after \"\(verb)\""))
                }
                if let error = extraArgument(at: 2) { return .failure(error) }
                let raw = tokens[1]
                guard let value = Int(raw), value > 0 else {
                    return .failure(StepDSLError("Invalid downscale value \"\(raw)\""))
                }
                steps.append(.downscale(maxLongEdge: value))
            case "strip":
                if let error = extraArgument(at: 1) { return .failure(error) }
                steps.append(.stripMetadata)
            default:
                return .failure(StepDSLError("Unknown step \"\(verb)\""))
            }
        }
        return .success(steps)
    }
}
