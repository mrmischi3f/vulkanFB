const std = @import("std");
const Window = @import("window.zig").Window;
const Engine = @import("core/engine.zig").Engine;
const thread = @import("core/threading/thread.zig");
const Shared = @import("core/threading/shared.zig").Shared;
const physics = @import("core/physics/engine.zig");

// Used by every thread, so it lives for the whole program
var shared: Shared = .{};

pub fn main(init: std.process.Init) !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();

    const io = init.io;
    const allocator = gpa.allocator();
    shared.setAllocator(allocator);

    var window = Window.init(allocator, 1920, 1080, "Vulkan Stuff");
    try window.create();
    defer window.close();

    var engine = Engine.create(allocator, io, &window, &shared);
    try engine.initialize();
    // Defers run in reverse: the engine (and its Vulkan surface) goes before the window
    defer engine.clean();

    const physics_thread = try thread.runInThread(physics.runPhysics, &shared, .{ .name = "Physics" });
    // Runs on every exit from main, including an error from render()
    defer {
        shared.running.store(false, .release);
        physics_thread.join();
    }

    while (true) {
        for (try window.pollEvents()) |event| {
            engine.handleEvent(event);
        }
        // Check right after the events: don't render a frame once close was requested
        if (window.shouldClose()) break;
        try engine.render();
    }
}
