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
    defer window.close();

    var engine = Engine.create(allocator, io, &window);
    try engine.initialize();
    // Defers run in reverse: the engine (and its Vulkan surface) goes before the window
    defer engine.clean();

    while (true) {
        for (try window.pollEvents()) |event| {
            engine.handleEvent(event);
        }
        // Check right after the events: don't render a frame once close was requested
        if (window.shouldClose()) break;
        try engine.render();
    }
}

test {
    // `zig build test` only runs the tests of files reachable from here
    _ = @import("math/matrix.zig");
    _ = @import("math/vector.zig");
    _ = @import("core/scene.zig");
}
