const std = @import("std");
const Window = @import("../window.zig").Window;
const Renderer = @import("renderer.zig").Renderer;
const Event = @import("events/event.zig").Event;
const CameraController = @import("cameraController.zig").CameraController;
const DebugUi = @import("debugUi.zig").DebugUi;
const scene_ = @import("scene.zig");
const Scene = scene_.Scene;
const ObjectId = scene_.ObjectId;
const vertex = @import("vertex.zig");
const matrix = @import("../math/matrix.zig");
const modelLoader = @import("modelLoader.zig");

/// Owns the Renderer (all Vulkan) and the Scene (all geometry) and drives them each frame.
pub const Engine = struct {
    allocator: std.mem.Allocator,
    io: std.Io,
    renderer: Renderer,
    scene: Scene,
    frameNumber: usize = 0,
    cube: ObjectId = 0,
    window: ?*Window,
    cameraController: CameraController = .{},
    debugUi: DebugUi = .{},
    lastFrameTime: ?std.Io.Timestamp = null,

    pub fn create(alloc: std.mem.Allocator, io: std.Io, window: *Window) Engine {
        return .{
            .allocator = alloc,
            .io = io,
            .renderer = Renderer.create(alloc, io, window),
            .scene = Scene.init(alloc),
            .window = window,
        };
    }

    pub fn initialize(self: *Engine) !void {
        try self.renderer.initialize();
        // Geometry only goes into the scene; the renderer uploads it on the first frame
        //self.cube = try self.scene.constructObject("Cube", &vertex.cube_vertices, &vertex.cube_indices);
        _ = try self.addModelFromFile("models/duck/Duck.gltf");
    }

    /// Loads a .gltf/.glb and adds it to the scene, named after the file ("Duck.gltf" -> "Duck").
    /// The renderer uploads it to the GPU on the next frame.
    pub fn addModelFromFile(self: *Engine, path: [:0]const u8) !ObjectId {
        const model = try modelLoader.loadModel(self.allocator, path);
        errdefer model.deinit(self.allocator); // addObject only takes ownership on success
        return self.scene.addObject(std.fs.path.stem(path), model.mesh, model.baseColor, .default);
    }

    pub fn render(self: *Engine) !void {
        const dt = self.frameTime();
        self.cameraController.update(&self.scene.camera, dt);

        // UI is built between beginUi() and drawFrame()
        self.renderer.beginUi();
        try self.debugUi.draw(&self.scene, &self.cameraController, self.window.?, dt, self.renderer.gpuFrameMs());

        // "Add Obj" picked a file: load it now. A bad file is reported, not fatal.
        if (self.debugUi.takeModelRequest()) |path| {
            defer self.allocator.free(path);
            if (self.addModelFromFile(path)) |_| {
                std.debug.print("[*] Added {s}\n", .{path});
            } else |err| {
                std.debug.print("[-] Could not load {s}: {s}\n", .{ path, @errorName(err) });
            }
        }
        try self.renderer.drawFrame(&self.scene);
        self.frameNumber += 1;
    }

    pub fn clean(self: *Engine) void {
        // Renderer first: it waits for the GPU and frees the GPU copies of the meshes
        self.renderer.clean();
        self.scene.deinit();
    }

    /// Passes the event down a chain of handlers, in priority order. Each one
    /// returns true when it used the event, which stops it going any further.
    pub fn handleEvent(self: *Engine, event: Event) void {
        // 1. ImGui: while it's using the keyboard (typing in a field), key presses are
        //    its own. Key-ups still go through so nothing below gets a stuck key.
        if (event == .key_down and self.debugUi.wantsKeyboard()) return;
        // Same for clicks over ImGui windows. Moves and button-ups still go through.
        if ((event == .left_button_down or event == .right_button_down) and self.debugUi.wantsMouse()) return;

        // 2. Engine-wide shortcuts
        if (event == .key_down and event.key_down == .ESCAPE) {
            self.window.?.triggerClose();
            return;
        }

        // 3. Camera
        if (self.cameraController.handleEvent(event)) return;

        // Nobody used it (mouse moves are too frequent to log)
        // if (event != .close and (event != .mouse_move or event != .left_button_down or event != .right_button_down)) {
        //     std.debug.print("Event: {any}\n", .{event});
        // }
    }

    /// Seconds since the previous frame. 0 on the first frame, and capped so a long
    /// stall (window dragged, breakpoint hit) doesn't teleport the camera.
    fn frameTime(self: *Engine) f32 {
        const now = std.Io.Timestamp.now(self.io, .awake);
        defer self.lastFrameTime = now;
        const last = self.lastFrameTime orelse return 0;
        const ns: f32 = @floatFromInt(last.durationTo(now).toNanoseconds());
        return @min(ns / std.time.ns_per_s, 0.1);
    }
};
