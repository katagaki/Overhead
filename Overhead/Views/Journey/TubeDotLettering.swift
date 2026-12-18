/// Original lettering for the Underground's 16-row indicator. Each hex value
/// describes one scan line, with the least significant bit on the right.
/// The baseline is row 12. Lowercase bowls start on row 3, with three rows
/// below the baseline for tails. The same letter always lights the same LEDs.
enum TubeDotLettering {
    struct Glyph {
        let width: Int
        let rows: [UInt16]

        init(_ pattern: String, top: Int = 0) {
            let bits = pattern.split(separator: " ").map { UInt16($0, radix: 16)! }
            precondition(bits.count + top <= 16)
            rows = Array(repeating: 0, count: top) + bits
            width = UInt16.bitWidth - (bits.max() ?? 0).leadingZeroBitCount
        }
    }

    static let glyphs: [Character: Glyph] = [
        "A": Glyph("038 038 06c 06c 06c 0c6 0c6 0c6 1ff 1ff 1c7 1c7 1c7"),
        "B": Glyph("1fc 1fe 1c7 1c7 1c7 1fe 1fc 1ce 1c7 1c7 1c7 1fe 1fc"),
        "C": Glyph("07e 0ff 1c7 1c0 1c0 1c0 1c0 1c0 1c0 1c0 1c7 0ff 07e"),
        "D": Glyph("1f8 1fc 1ce 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1ce 1fc 1f8"),
        "E": Glyph("1ff 1ff 1c0 1c0 1c0 1fc 1fc 1c0 1c0 1c0 1c0 1ff 1ff"),
        "F": Glyph("1ff 1ff 1c0 1c0 1c0 1fc 1fc 1c0 1c0 1c0 1c0 1c0 1c0"),
        "G": Glyph("07e 0ff 1c7 1c0 1c0 1c0 1df 1df 1c7 1c7 1c7 0ff 07e"),
        "H": Glyph("1c7 1c7 1c7 1c7 1c7 1ff 1ff 1c7 1c7 1c7 1c7 1c7 1c7"),
        "I": Glyph("7f 7f 1c 1c 1c 1c 1c 1c 1c 1c 1c 7f 7f"),
        "J": Glyph("07 07 07 07 07 07 07 07 07 07 77 7f 3e"),
        "K": Glyph("1c7 1ce 1dc 1f8 1f0 1f0 1f8 1fc 1de 1cf 1c7 1c7 1c7"),
        "L": Glyph("e0 e0 e0 e0 e0 e0 e0 e0 e0 e0 e0 ff ff"),
        "M": Glyph("3c0f 3e1f 3f3f 3bf7 3bf7 39e7 38c7 3807 3807 3807 3807 3807 3807"),
        "N": Glyph("387 387 387 3c7 3e7 3e7 3b7 3b7 39f 38f 387 387 387"),
        "O": Glyph("07c 0fe 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1c7 0fe 07c"),
        "P": Glyph("1fc 1fe 1c7 1c7 1c7 1c7 1fe 1fc 1c0 1c0 1c0 1c0 1c0"),
        "Q": Glyph("07c 0fe 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1df 1cf 0fe 07f 007"),
        "R": Glyph("1fc 1fe 18e 18e 18e 1fc 1fc 1bc 1bc 18e 18e 187 187"),
        "S": Glyph("07e 0ff 1c7 1c0 1c0 0fc 07e 007 007 007 1c7 1fe 0fc"),
        "T": Glyph("7ff 7ff 070 070 070 070 070 070 070 070 070 070 070"),
        "U": Glyph("1c7 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1c7 0fe 07c"),
        "V": Glyph("1c7 1c7 1c7 1c7 0c6 0c6 0c6 06c 06c 06c 038 038 038"),
        "W": Glyph("1c07 1c07 1c07 1c07 1cc7 1cc7 1de7 0db6 0db6 0db6 0f1e 060c 060c"),
        "X": Glyph("1c7 1c7 0c6 0c6 06c 038 038 038 06c 0c6 0c6 1c7 1c7"),
        "Y": Glyph("1c7 1c7 0c6 0c6 06c 06c 038 038 038 038 038 038 038"),
        "Z": Glyph("1ff 1ff 007 00e 01c 038 070 0e0 1c0 1c0 1c0 1ff 1ff"),
        "a": Glyph("07c 0fe 006 07f 0ff 183 183 183 0ff 07f", top: 3),
        "b": Glyph("1c0 1c0 1c0 1fc 1fe 1c7 1c7 1c7 1c7 1c7 1c7 1fe 1fc"),
        "c": Glyph("3e 7f e7 e0 e0 e0 e0 e7 7f 3e", top: 3),
        "d": Glyph("007 007 007 07f 0ff 1c7 1c7 1c7 1c7 1c7 1c7 0ff 07f"),
        "e": Glyph("07c 0fe 1c7 1c7 1ff 1ff 1c0 1c3 0ff 07e", top: 3),
        "f": Glyph("1f 3f 38 fe fe 38 38 38 38 38 38 38 38"),
        "g": Glyph("07f 0ff 1c7 1c7 1c7 1c7 1c7 0ff 07f 007 1c7 1fe 0fc", top: 3),
        "h": Glyph("e0 e0 e0 fc fe e7 e3 e3 e3 e3 e3 e3 e3"),
        "i": Glyph("7 7 0 7 7 7 7 7 7 7 7 7 7"),
        "j": Glyph("07 07 00 07 07 07 07 07 07 07 07 07 07 07 3e 3c"),
        "k": Glyph("e0 e0 e0 e7 ee fc f8 f8 fc fe ef e7 e7"),
        "l": Glyph("18 18 18 18 18 18 18 18 18 18 18 1f 0f"),
        "m": Glyph("1eee 1fff 1ce7 1ce7 1ce7 1ce7 1ce7 1ce7 1ce7 1ce7", top: 3),
        "n": Glyph("1dc 1fe 1ef 1c3 1c3 1c3 1c3 1c3 1c3 1c3", top: 3),
        "o": Glyph("07c 0fe 1c7 183 183 183 183 1c7 0fe 07c", top: 3),
        // S Stock “Ruislip”. The p has a two-column stem below the bowl.
        "p": Glyph("1be 1ff 1c7 183 183 183 183 1c7 1fe 1bc 180 180 180", top: 3),
        "q": Glyph("07f 0ff 1c7 1c7 1c7 1c7 1c7 1c7 0ff 07f 007 007 007", top: 3),
        "r": Glyph("77 7f 78 70 70 70 70 70 70 70", top: 3),
        "s": Glyph("3e 7f 61 60 7e 3f 03 43 7f 3e", top: 3),
        "t": Glyph("00 38 38 7f 7f 38 38 38 38 38 38 1f 0f"),
        "u": Glyph("c3 c3 c3 c3 c3 c3 c3 e7 7f 3f", top: 3),
        "v": Glyph("1c7 1c7 1c7 0ee 0ee 0ee 07c 07c 038 038", top: 3),
        "w": Glyph("1c07 1c07 1ce7 1ce7 0eee 0ffe 0fbe 071c 071c 071c", top: 3),
        "x": Glyph("63 63 36 36 1c 1c 36 36 63 63", top: 3),
        "y": Glyph("1c7 1c7 1c7 0ee 0ee 0ee 07c 07c 038 038 070 1e0 1c0", top: 3),
        "z": Glyph("ff ff 07 0e 1c 38 70 e0 ff ff", top: 3),
        // Romanised names use the same dot pitch and baseline as the
        // announcement. Reserve two rows for the bar and one for clearance.
        "ā": Glyph("0fe 0fe 000 07c 0fe 006 07f 0ff 183 183 183 0ff 07f"),
        "ē": Glyph("0fe 0fe 000 07c 0fe 1c7 1c7 1ff 1ff 1c0 1c3 0ff 07e"),
        "ī": Glyph("1f 1f 00 0e 0e 0e 0e 0e 0e 0e 0e 0e 0e"),
        "ō": Glyph("0fe 0fe 000 07c 0fe 1c7 183 183 183 183 1c7 0fe 07c"),
        "ū": Glyph("7e 7e 00 c3 c3 c3 c3 c3 c3 c3 e7 7f 3f"),
        "Ā": Glyph("0fe 0fe 000 038 06c 06c 0c6 0c6 1ff 1ff 1c7 1c7 1c7"),
        "Ē": Glyph("0fe 0fe 000 1ff 1ff 1c0 1c0 1fc 1fc 1c0 1c0 1ff 1ff"),
        "Ī": Glyph("7f 7f 00 7f 7f 1c 1c 1c 1c 1c 1c 7f 7f"),
        "Ō": Glyph("0fe 0fe 000 07c 0fe 1c7 1c7 1c7 1c7 1c7 1c7 0fe 07c"),
        "Ū": Glyph("0fe 0fe 000 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1c7 0fe 07c"),
        ".": Glyph("3 3", top: 11),
        "·": Glyph("3 3", top: 7),
        "-": Glyph("1f 1f", top: 8),
        "(": Glyph("03 07 0e 0c 1c 18 18 18 18 18 1c 0c 0e 07 03"),
        ")": Glyph("18 1c 0e 06 07 03 03 03 03 03 07 06 0e 1c 18"),
        "/": Glyph("03 03 06 06 0c 0c 18 18 30 30 60 60 c0"),
        ",": Glyph("7 7 3 6", top: 11),
        ":": Glyph("3 3 0 0 0 0 0 3 3", top: 4),
        "–": Glyph("ff ff", top: 8),
        "’": Glyph("7 7 3 6"),
        "'": Glyph("7 7 3 6"),
        "&": Glyph("078 0fc 0cc 0cc 078 0f0 1db 18f 187 18e 1ce 0ff 07b"),
        "0": Glyph("07c 0fe 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1c7 1c7 0fe 07c"),
        "1": Glyph("0c 1c 3c 0c 0c 0c 0c 0c 0c 0c 0c 3f 3f"),
        "2": Glyph("7c fe e7 07 07 0e 1c 38 70 e0 e0 ff ff"),
        "3": Glyph("7c fe e7 07 07 3e 3e 07 07 07 e7 fe 7c"),
        "4": Glyph("1c 1c 3c 7c 6c dc dc ff ff 1c 1c 1c 1c"),
        "5": Glyph("ff ff e0 e0 fc fe e7 07 07 07 e7 fe 7c"),
        "6": Glyph("3e 7f e0 e0 fc fe e7 e7 e7 e7 e7 7e 3c"),
        "7": Glyph("ff ff 07 07 0e 0c 1c 18 38 30 30 30 30"),
        "8": Glyph("3c 7e e7 e7 e7 7e 7e e7 e7 e7 e7 7e 3c"),
        "9": Glyph("3c 7e e7 e7 e7 e7 7f 3f 07 07 07 fe 7c")
    ]

    static let wordGap = 5

    static func layout(_ message: String) -> [(x: Int, glyph: Glyph)]? {
        var result: [(Int, Glyph)] = []
        var x = 0
        for letter in message {
            if letter == " " { x += wordGap - 1; continue }
            guard let glyph = glyphs[letter] else { return nil }
            result.append((x, glyph))
            x += glyph.width + 1
        }
        return result.isEmpty ? nil : result
    }
}
