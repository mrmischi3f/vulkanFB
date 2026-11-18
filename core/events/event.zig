const std = @import("std");
const MSG = @import("../../window.zig").MSG;
const WindowEvents = @import("windowsEvents.zig").WindowEvents;
const KeyCode = @import("keycodes.zig").KeyCode;

pub const Event = union(enum) {
    key_down: KeyCode, // virtual-key code
    key_up: KeyCode,
    mouse_move: struct { x: i16, y: i16 },
    mouse_wheel: i16,
    resized: struct { width: u32, height: u32 },
    close, // no data: just the tag
};

/// The Event for a Windows message, or null for messages we don't handle.
pub fn emitEvent(msg: *const MSG) ?Event {
    const winEvent = WindowEvents.retWindowEvent(msg.message);
    switch (winEvent) {
        WindowEvents.KEY_DOWN => {
            return .{ .key_down = KeyCode.fromWParam(msg.wParam) };
        },
        // Most messages (mouse moves, paints, timers...) aren't handled: ignore them
        else => {
            return null;
        },
    }
}
