const MSG = @import("../../window.zig").MSG;
const WindowEvents = @import("windowsEvents.zig").WindowEvents;
const KeyCode = @import("keycodes.zig").KeyCode;

/// Cursor position in client-area pixels. Signed: negative while dragging outside the window.
pub const MousePos = struct { x: i16, y: i16 };

pub const Event = union(enum) {
    key_down: KeyCode, // virtual-key code
    key_up: KeyCode,
    left_button_down: MousePos,
    right_button_down: MousePos,
    right_button_up: MousePos,
    mouse_move: MousePos,
    focus_lost, // window lost keyboard focus (e.g. Alt-Tab): held keys won't get their key-up
};

/// Mouse messages pack the cursor position into lParam: x in the low 16 bits,
/// y in the high 16. Both are signed (negative while dragging outside the window).
fn mousePos(lParam: isize) MousePos {
    const lp: usize = @bitCast(lParam);
    return .{
        .x = @bitCast(@as(u16, @truncate(lp))),
        .y = @bitCast(@as(u16, @truncate(lp >> 16))),
    };
}

/// The Event for a queued Windows message, or null for messages we don't handle.
pub fn fromMessage(msg: *const MSG) ?Event {
    return switch (WindowEvents.fromMessageId(msg.message)) {
        .KEY_DOWN => .{ .key_down = KeyCode.fromWParam(msg.wParam) },
        .KEY_UP => .{ .key_up = KeyCode.fromWParam(msg.wParam) },
        .LEFT_BUTTON_DOWN => .{ .left_button_down = mousePos(msg.lParam) },
        .RIGHT_BUTTON_DOWN => .{ .right_button_down = mousePos(msg.lParam) },
        .RIGHT_BUTTON_UP => .{ .right_button_up = mousePos(msg.lParam) },
        .MOUSE_MOVE => .{ .mouse_move = mousePos(msg.lParam) },
        else => null, // paints, timers, ...
    };
}
