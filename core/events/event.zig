const std = @import("std");
const MSG = @import("../../window.zig").MSG;
const WindowEvents = @import("windowsEvents.zig").WindowEvents;
const KeyCode = @import("keycodes.zig").KeyCode;

pub const Event = union(enum) {
    key_down: KeyCode, // virtual-key code
    key_up: KeyCode,
    left_button_down: struct { x: i16, y: i16 },
    right_button_down: struct { x: i16, y: i16 },
    right_button_up: struct { x: i16, y: i16 },
    mouse_move: struct { x: i16, y: i16 },
    mouse_wheel: i16,
    resized: struct { width: u32, height: u32 },
    focus_lost, // window lost keyboard focus (e.g. Alt-Tab): held keys won't get their key-up
    close, // no data: just the tag
};

const MousePos = struct { x: i16, y: i16 };

/// Mouse messages pack the cursor position into lParam: x in the low 16 bits,
/// y in the high 16. Both are signed (negative while dragging outside the window).
fn mousePos(lParam: isize) MousePos {
    const lp: usize = @bitCast(lParam);
    return .{
        .x = @bitCast(@as(u16, @truncate(lp))),
        .y = @bitCast(@as(u16, @truncate(lp >> 16))),
    };
}

/// The Event for a Windows message, or null for messages we don't handle.
pub fn emitEvent(msg: *const MSG) ?Event {
    const winEvent = WindowEvents.retWindowEvent(msg.message);
    switch (winEvent) {
        WindowEvents.KEY_DOWN => {
            return .{ .key_down = KeyCode.fromWParam(msg.wParam) };
        },
        WindowEvents.KEY_UP => {
            return .{ .key_up = KeyCode.fromWParam(msg.wParam) };
        },
        WindowEvents.LEFT_BUTTON_DOWN => {
            const pos = mousePos(msg.lParam);
            return .{ .left_button_down = .{ .x = pos.x, .y = pos.y } };
        },
        WindowEvents.RIGHT_BUTTON_DOWN => {
            const pos = mousePos(msg.lParam);
            return .{ .right_button_down = .{ .x = pos.x, .y = pos.y } };
        },
        WindowEvents.RIGHT_BUTTON_UP => {
            const pos = mousePos(msg.lParam);
            return .{ .right_button_up = .{ .x = pos.x, .y = pos.y } };
        },
        WindowEvents.MOUSE_MOVE => {
            const pos = mousePos(msg.lParam);
            return .{ .mouse_move = .{ .x = pos.x, .y = pos.y } };
        },
        // Most messages (paints, timers, ...) aren't handled: ignore them
        else => {
            //std.debug.print("Event: {any}\n", .{msg.message});
            return null;
        },
    }
}
