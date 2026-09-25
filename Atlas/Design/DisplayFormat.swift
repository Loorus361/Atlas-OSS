import Foundation

/// Shared display formatting; stored quantities retain their full precision.
enum DisplayFormat {
    static func number(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(0...1)))
    }
}
