const std = @import("std");
const Window = @import("window.zig").Window;
const Engine = @import("engine.zig").Engine;
const vk = @cImport({
    @cInclude("volk.h");
});
pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();

    const allocator = gpa.allocator();
    var window = Window.init(allocator, 800, 800, "Vulkan Stuff");
    _ = Engine.init(allocator, &window);
    try window.create();
    while (!window.shouldClose()) {
        window.pollEvents();
    }
}
