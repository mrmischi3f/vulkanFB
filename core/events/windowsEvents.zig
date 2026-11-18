pub const WindowEvents = enum(c_uint) {
    KEY_DOWN = 0x100,
    KEY_UP = 0x101,
    LEFT_BUTTON_DOWN = 0x201,
    RIGHT_BUTTON_DOWN = 0x204,
    _, // non-exhaustive: any other message number is still a valid value

    pub fn retWindowEvent(num: c_uint) WindowEvents {
        return @fromBackingInt(@intCast(num));
    }
};
