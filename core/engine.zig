const std = @import("std");
const Window = @import("../window.zig").Window;
const Renderer = @import("renderer.zig").Renderer;
const Event = @import("events/event.zig").Event;
const scene_ = @import("scene.zig");
const Scene = scene_.Scene;
const ObjectId = scene_.ObjectId;
const vertex = @import("vertex.zig");
const matrix = @import("../math/matrix.zig");

/// Owns the Renderer (all Vulkan) and the Scene (all geometry) and drives them each frame.
pub const Engine = struct {
    allocator: std.mem.Allocator,
    renderer: Renderer,
    scene: Scene,
    frameNumber: usize = 0,
    cube: ObjectId = 0,
    window: ?*Window,

    pub fn create(alloc: std.mem.Allocator, io: std.Io, window: *Window) Engine {
        return .{
            .allocator = alloc,
            .renderer = Renderer.create(alloc, io, window),
            .scene = Scene.init(alloc),
            .window = window,
        };
    }

    pub fn initialize(self: *Engine) !void {
        try self.renderer.initialize();

        // Geometry only goes into the scene; the renderer uploads it on the first frame
        self.cube = try self.scene.addObject(&vertex.cube_vertices, &vertex.cube_indices, matrix.identity());
    }

    pub fn render(self: *Engine) !void {
        // Spin the cube
        const t: f32 = @as(f32, @floatFromInt(self.frameNumber)) * 0.01;
        self.scene.getObject(self.cube).transform = matrix.mul(matrix.rotY(t), matrix.rotX(t * 0.5));

        try self.renderer.drawFrame(&self.scene);
        self.frameNumber += 1;
    }

    pub fn clean(self: *Engine) void {
        // Renderer first: it waits for the GPU and frees the GPU copies of the meshes
        self.renderer.clean();
        self.scene.deinit();
    }

    pub fn handleEvent(self: *Engine, event: Event) void {
        if (event == .key_down and event.key_down == .ESCAPE) {
            self.window.?.triggerClose();
        } else if (event != .close) {
            std.debug.print("Event: {any}\n", .{event});
        }
    }
};
