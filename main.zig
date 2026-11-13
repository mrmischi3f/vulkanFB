const std = @import("std");
const Window = @import("window.zig").Window;
const Engine = @import("core/engine.zig").Engine;

pub fn main(init: std.process.Init) !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();
    const io = init.io;

    const allocator = gpa.allocator();
    var window = Window.init(allocator, 1280, 720, "Vulkan Stuff");
    try window.create();

    var engine = Engine.create(allocator, io, &window);
    try engine.initialize();
    errdefer engine.clean();

    while (!window.shouldClose()) {
        window.pollEvents();
        try engine.render();
    }

    engine.clean();
    window.close();
}
