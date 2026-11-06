const std = @import("std");
const Window = @import("window.zig").Window;

pub const Engine = struct {
    allocator: std.mem.Allocator,
    window: ?*Window,

    pub fn init(alloc: std.mem.Allocator, window: *Window) Engine {
        return .{
            .allocator = alloc,
            .window = window,
        };
    }
};
