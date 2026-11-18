const std = @import("std");
const MSG = @import("../../window.zig").MSG;
const WindowEvents = @import("windowsEvents.zig").WindowEvents;
const KeyCode = @import("keycodes.zig").KeyCode;

pub const Event = union(enum) {
    key_down: KeyCode, // virtual-key code
    key_up: KeyCode,
    left_button_down: struct { x: i16, y: i16 },
    right_button_down: struct { x: i16, y: i16 },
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
        WindowEvents.KEY_UP => {
            return .{ .key_up = KeyCode.fromWParam(msg.wParam) };
        },
        WindowEvents.LEFT_BUTTON_DOWN => {
            const mousePos: u32 = @intCast(msg.lParam); // 1. make it unsigned
            const x: i16 = @bitCast(@as(u16, @truncate(mousePos))); // 2. low 16 bits
            const y: i16 = @bitCast(@as(u16, @truncate(mousePos >> 16)));
            return .{ .left_button_down = .{ .x = x, .y = y } };
        },
        WindowEvents.RIGHT_BUTTON_DOWN => {
            const mousePos: u32 = @intCast(msg.lParam); // 1. make it unsigned
            const x: i16 = @bitCast(@as(u16, @truncate(mousePos))); // 2. low 16 bits
            const y: i16 = @bitCast(@as(u16, @truncate(mousePos >> 16)));
            return .{ .right_button_down = .{ .x = x, .y = y } };
        },
        // Most messages (mouse moves, paints, timers...) aren't handled: ignore them
        else => {
            //std.debug.print("Event: {any}\n", .{msg.message});
            return null;
        },
    }
}
