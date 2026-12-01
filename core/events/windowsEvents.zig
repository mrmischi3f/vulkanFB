/// The Windows message numbers (WM_*) the engine turns into Events (see event.zig).
pub const WindowEvents = enum(c_uint) {
    KEY_DOWN = 0x100,
    KEY_UP = 0x101,
    MOUSE_MOVE = 0x200,
    LEFT_BUTTON_DOWN = 0x201,
    RIGHT_BUTTON_DOWN = 0x204,
    RIGHT_BUTTON_UP = 0x205,
    _, // non-exhaustive: any other message number is still a valid value

    pub fn fromMessageId(num: c_uint) WindowEvents {
        return @fromBackingInt(@intCast(num));
    }
};
