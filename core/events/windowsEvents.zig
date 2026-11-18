pub const WindowEvents = enum(c_uint) {
    KEY_DOWN = 0x100,
    _, // non-exhaustive: any other message number is still a valid value

    pub fn retWindowEvent(num: c_uint) WindowEvents {
        return @fromBackingInt(@intCast(num));
    }
};
