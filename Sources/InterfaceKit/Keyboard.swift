import AppKit

public enum KeyCode {
    public static let z: UInt16 = 6
    public static let returnKey: UInt16 = 36
    public static let tab: UInt16 = 48
    public static let space: UInt16 = 49
    public static let delete: UInt16 = 51
    public static let escape: UInt16 = 53
    public static let enter: UInt16 = 76
    public static let f2: UInt16 = 120
    public static let left: UInt16 = 123
    public static let right: UInt16 = 124
    public static let down: UInt16 = 125
    public static let up: UInt16 = 126
}

extension NSEvent {
    public var shortcutModifiers: ModifierFlags {
        modifierFlags.intersection([.command, .option, .shift, .control])
    }
}
