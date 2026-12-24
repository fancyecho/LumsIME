import AppKit

/// Rime modifier masks (X11 style).
enum RimeMask {
    static let shift: Int32 = 1 << 0
    static let lock: Int32 = 1 << 1
    static let control: Int32 = 1 << 2
    static let alt: Int32 = 1 << 3
    static let superKey: Int32 = 1 << 26
    static let release: Int32 = 1 << 30
}

/// The keysyms (X11's) of the keys that don't type anything, and of the space bar.
enum Key {
    static let space: Int32 = 0x20, minus: Int32 = 0x2d, equal: Int32 = 0x3d
    static let backspace: Int32 = 0xff08, tab: Int32 = 0xff09, enter: Int32 = 0xff0d, escape: Int32 = 0xff1b, delete: Int32 = 0xffff
    static let home: Int32 = 0xff50, left: Int32 = 0xff51, up: Int32 = 0xff52, right: Int32 = 0xff53, down: Int32 = 0xff54
    static let pageUp: Int32 = 0xff55, pageDown: Int32 = 0xff56, end: Int32 = 0xff57, keypadEnter: Int32 = 0xff8d
}

/// Translates macOS key events into X11 keysyms understood by librime.
enum KeyMap {
    static func mask(_ flags: NSEvent.ModifierFlags) -> Int32 {
        var m: Int32 = 0
        if flags.contains(.shift) { m |= RimeMask.shift }
        if flags.contains(.capsLock) { m |= RimeMask.lock }
        if flags.contains(.control) { m |= RimeMask.control }
        if flags.contains(.option) { m |= RimeMask.alt }
        if flags.contains(.command) { m |= RimeMask.superKey }
        return m
    }

    static func keysym(for event: NSEvent) -> Int32? {
        switch event.keyCode {
        case 36: return 0xff0d   // Return
        case 76: return 0xff8d   // KP_Enter
        case 48: return 0xff09   // Tab
        case 49: return 0x20     // space
        case 51: return 0xff08   // BackSpace
        case 53: return 0xff1b   // Escape
        case 117: return 0xffff  // Delete
        case 123: return 0xff51  // Left
        case 124: return 0xff53  // Right
        case 125: return 0xff54  // Down
        case 126: return 0xff52  // Up
        case 115: return 0xff50  // Home
        case 119: return 0xff57  // End
        case 116: return 0xff55  // Page_Up
        case 121: return 0xff56  // Page_Down
        default: break
        }
        // Real key events strip Shift from charactersIgnoringModifiers too (Shift+' reports "'"),
        // so take the typed character unless Command/Control/Option turned it into something else.
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        let chars = flags.isEmpty ? event.characters : event.charactersIgnoringModifiers
        guard let scalar = chars?.unicodeScalars.first else { return nil }
        let v = scalar.value
        if v >= 0x20 && v < 0x7f { return Int32(v) }
        // F1–F12, Help, Insert and the like arrive as Apple's private-use function-key
        // characters (U+F700–U+F8FF): keys, not text Rime should read.
        if v >= 0xa0 && !isFunctionKey(scalar) { return Int32(0x0100_0000 + v) }
        return nil
    }

    /// One of the characters AppKit reports for non-text keys (arrows, F-keys, Home/End…).
    static func isFunctionKey(_ scalar: Unicode.Scalar) -> Bool {
        (0xF700...0xF8FF).contains(scalar.value)
    }

    /// The characters of a key that types text: printable, with no control or function keys.
    static func isText(_ characters: String) -> Bool {
        !characters.isEmpty && characters.unicodeScalars.allSatisfy {
            $0.value >= 0x20 && $0.value != 0x7f && !isFunctionKey($0)
        }
    }

    /// The character a printable keysym types.
    static func character(_ sym: Int32) -> String? {
        (0x21...0x7e).contains(sym) ? String(UnicodeScalar(UInt8(sym))) : nil
    }

    /// A mark that can't be part of an input: it writes the word before it. (Not `'` and `` ` ``, which
    /// belong to pinyin, nor `-` `=` `[` `]`, which choose.)
    static func endsWord(_ sym: Int32) -> Bool {
        character(sym).map { ",.?!;:\\\"/<>(){}@#$%^&*~|_+".contains($0) } ?? false
    }

    /// Keysym and flag for a modifier key reported via `flagsChanged`.
    static func modifier(_ keyCode: UInt16) -> (keysym: Int32, flag: NSEvent.ModifierFlags)? {
        switch keyCode {
        case 56: return (0xffe1, .shift)     // Shift_L
        case 60: return (0xffe2, .shift)     // Shift_R
        case 59: return (0xffe3, .control)   // Control_L
        case 62: return (0xffe4, .control)   // Control_R
        case 58: return (0xffe9, .option)    // Alt_L
        case 61: return (0xffea, .option)    // Alt_R
        case 55: return (0xffeb, .command)   // Super_L
        case 54: return (0xffec, .command)   // Super_R
        case 57: return (0xffe5, .capsLock)  // Caps_Lock
        default: return nil
        }
    }
}
