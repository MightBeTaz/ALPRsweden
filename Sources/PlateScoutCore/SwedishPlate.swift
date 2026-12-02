import Foundation

/// Validation and OCR clean-up for Swedish registration numbers.
///
/// Standard format: three letters, two digits, then a digit or a letter
/// (`ABC123`, and since 2019 also `ABC12D`). The letters I, Q and V are never
/// used, and O is not used in the last position.
public enum SwedishPlate {
    public static let letters: Set<Character> = Set("ABCDEFGHJKLMNOPRSTUWXYZ")
    public static let lastLetters: Set<Character> = letters.subtracting(["O"])
    public static let digits: Set<Character> = Set("0123456789")

    /// Characters OCR commonly confuses, mapped towards a letter.
    static let toLetter: [Character: Character] = [
        "0": "O", "1": "L", "2": "Z", "4": "A", "5": "S", "6": "G", "7": "T", "8": "B",
        "I": "L", "Q": "O", "V": "U",
    ]
    /// ...and towards a digit.
    static let toDigit: [Character: Character] = [
        "O": "0", "D": "0", "Q": "0", "U": "0", "I": "1", "L": "1", "J": "1", "T": "7",
        "Z": "2", "S": "5", "B": "8", "G": "6", "A": "4",
    ]

    /// Uppercases and removes everything but letters and digits.
    public static func clean(_ raw: String) -> String {
        String(raw.uppercased().filter { $0.isLetter || $0.isNumber })
    }

    /// True if `text` is a valid standard Swedish plate (already cleaned).
    public static func isValid(_ text: String) -> Bool {
        let c = Array(text)
        guard c.count == 6 else { return false }
        return letters.contains(c[0]) && letters.contains(c[1]) && letters.contains(c[2])
            && digits.contains(c[3]) && digits.contains(c[4])
            && (digits.contains(c[5]) || lastLetters.contains(c[5]))
    }

    /// Personalised plates ("egna skyltar"): 2–7 characters, at least one letter.
    public static func isValidPersonal(_ text: String) -> Bool {
        (2...7).contains(text.count)
            && text.allSatisfy { $0.isNumber || ("A"..."Z").contains($0) || "ÅÄÖ".contains($0) }
            && text.contains { $0.isLetter }
    }

    /// Tries to turn an OCR string into a valid standard plate.
    /// - Returns: the corrected plate and how many characters had to be changed.
    public static func correct(_ raw: String) -> (plate: String, corrections: Int)? {
        let c = Array(clean(raw))
        guard c.count == 6 else { return nil }
        var out: [Character] = []
        var fixes = 0
        for (i, ch) in c.enumerated() {
            switch i {
            case 0...2:
                if letters.contains(ch) { out.append(ch) }
                else if let m = toLetter[ch], letters.contains(m) { out.append(m); fixes += 1 }
                else { return nil }
            case 3, 4:
                if digits.contains(ch) { out.append(ch) }
                else if let m = toDigit[ch] { out.append(m); fixes += 1 }
                else { return nil }
            default:
                // Last position: digit or letter are both legal, so only fix the
                // characters that are illegal there.
                if digits.contains(ch) || lastLetters.contains(ch) { out.append(ch) }
                else if ch == "O" || ch == "Q" { out.append("0"); fixes += 1 }
                else if ch == "I" { out.append("1"); fixes += 1 }
                else if ch == "V" { out.append("U"); fixes += 1 }
                else { return nil }
            }
        }
        let s = String(out)
        return isValid(s) ? (s, fixes) : nil
    }

    /// Picks the most plausible plate among OCR candidates.
    ///
    /// Each candidate is scored by its confidence, minus a penalty per corrected
    /// character. Personalised plates are only considered when `allowPersonal` is
    /// set, and are ranked below standard plates of similar confidence.
    public static func best(from candidates: [PlateCandidate], allowPersonal: Bool = false,
                            correctionPenalty: Double = 6) -> (plate: String, score: Double)? {
        var best: (String, Double)?
        for cand in candidates {
            var option: (String, Double)?
            if let fixed = correct(cand.text) {
                option = (fixed.plate, cand.confidence - Double(fixed.corrections) * correctionPenalty)
            } else if allowPersonal {
                let cleaned = clean(cand.text)
                if isValidPersonal(cleaned) { option = (cleaned, cand.confidence - 10) }
            }
            if let o = option, o.1 > (best?.1 ?? -.infinity) { best = o }
        }
        return best.map { (plate: $0.0, score: $0.1) }
    }

    /// Display form with a space, as printed on the plate: `ABC 12D`.
    public static func formatted(_ plate: String) -> String {
        guard plate.count == 6 else { return plate }
        return "\(plate.prefix(3)) \(plate.suffix(3))"
    }
}
