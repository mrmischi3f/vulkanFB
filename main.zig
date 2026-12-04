const std = @import("std");
const Window = @import("window.zig").Window;
const Engine = @import("core/engine.zig").Engine;

pub fn main(init: std.process.Init) !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();
    const io = init.io;

    const allocator = gpa.allocator();
    var window = Window.init(allocator, 1920, 1080, "Vulkan Stuff");
    try window.create();

    var engine = Engine.create(allocator, io, &window);
    try engine.initialize();
    errdefer engine.clean();

    while (true) {
        for (try window.pollEvents()) |event| {
            engine.handleEvent(event);
        }
        // Check right after the events: don't render a frame once close was requested
        if (window.shouldClose()) break;
        try engine.render();
    }

    engine.clean();
    window.close();
}
