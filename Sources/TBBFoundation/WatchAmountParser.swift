import Foundation

public enum WatchAmountParser {
    /// Parses a positive, ungrouped localized decimal exactly into minor units.
    public static func minorUnits(_ input: String, fractionDigits: Int, decimalSeparator: String) -> Int64? {
        guard (0...6).contains(fractionDigits), !decimalSeparator.isEmpty else { return nil }
        let parts = input.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: decimalSeparator)
        guard parts.count <= 2, !parts[0].isEmpty,
              parts.allSatisfy({ $0.allSatisfy { $0 >= "0" && $0 <= "9" } }),
              parts.count == 1 || (!parts[1].isEmpty && parts[1].count <= fractionDigits),
              let whole = Int64(parts[0]) else { return nil }
        let power = (0..<fractionDigits).reduce(Int64(1)) { value, _ in value * 10 }
        let (major, overflow) = whole.multipliedReportingOverflow(by: power)
        guard !overflow else { return nil }
        let fractionText = parts.count == 2 ? parts[1] : ""
        let padded = fractionText + String(repeating: "0", count: fractionDigits - fractionText.count)
        let fraction = Int64(padded) ?? 0
        let (total, sumOverflow) = major.addingReportingOverflow(fraction)
        guard !sumOverflow, total > 0 else { return nil }
        return total
    }
}
