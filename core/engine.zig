const std = @import("std");
const Window = @import("../window.zig").Window;
const Renderer = @import("renderer.zig").Renderer;
const Event = @import("events/event.zig").Event;
const CameraController = @import("cameraController.zig").CameraController;
const DebugUi = @import("debugUi.zig").DebugUi;
const scene_ = @import("scene.zig");
const Scene = scene_.Scene;
const Material = scene_.Material;
const ObjectId = scene_.ObjectId;
const vertex = @import("vertex.zig");
const Vec3 = @import("../math/vector.zig").Vec3;
const modelLoader = @import("modelLoader.zig");
const Shared = @import("threading/shared.zig").Shared;
const BodyKind = @import("threading/shared.zig").BodyKind;
const internals = @import("threading/internals.zig");
const physics = @import("physics/engine.zig");

/// Owns the Renderer (all Vulkan) and the Scene (all geometry) and drives them each frame.
pub const Engine = struct {
    allocator: std.mem.Allocator,
    io: std.Io,
    renderer: Renderer,
    scene: Scene,
    lightCube: ObjectId = 0, // small unlit cube marking the light; see syncLightCube
    window: *Window,
    shared: *Shared,
    cameraController: CameraController = .{},
    debugUi: DebugUi = .{},
    lastFrameTime: ?std.Io.Timestamp = null,

    pub fn create(alloc: std.mem.Allocator, io: std.Io, window: *Window, shared: *Shared) Engine {
        return .{
            .allocator = alloc,
            .io = io,
            .renderer = Renderer.create(alloc, io, window),
            .scene = Scene.init(alloc, io),
            .window = window,
            .shared = shared,
        };
    }

    pub fn initialize(self: *Engine) !void {
        try self.renderer.initialize();
        // Geometry only goes into the scene; the renderer uploads it on the first frame
        const duckId = try self.addModelFromFile("models/duck/Duck.gltf");
        const plainId = try self.addModelFromFile("models/box/Box.gltf");

        const plain = self.scene.getObject(plainId);
        plain.transform.scale = .{ .x = 10, .y = 0.1, .z = 10 };
        self.enablePhysics(plainId, .static);

        const duck = self.scene.getObject(duckId);
        duck.transform.position.y = 5;
        duck.transform.rotation.z = 0.5; // tilted, so it tumbles when it lands
        self.enablePhysics(duckId, .dynamic);

        // A small cube at the light's position: select "Light" and drag it with the gizmo
        self.lightCube = try self.scene.constructObject("Light", &vertex.cube_vertices, &vertex.cube_indices);
        const cube = self.scene.getObject(self.lightCube);
        cube.transform.position = Vec3.fromArray(self.scene.lighting.lightPos);
        cube.transform.scale = Vec3.splat(0.1); // the cube spans -1..1, so 0.2 units wide
        cube.unlit = true; // the light sits inside it: lit normally, every face would be dark

        self.debugUi.windowPtr = self.window;
        self.debugUi.scenePtr = &self.scene;

        //try self.scene.addSkybox();
        //try self.renderer.createSkyboxTexture(self.scene.skybox.?.images.items);
        //self.scene.skybox.?.deinit(); // the GPU has its own copy now: free the ~100 MB of pixels
    }

    /// The light cube and lighting.lightPos are the same point. During the UI the gizmo can
    /// move the cube and the "Light Pos" slider can move the light: whichever changed wins.
    fn syncLightCube(self: *Engine, lightPosBefore: [3]f32) void {
        const cube = &self.scene.getObject(self.lightCube).transform;
        const lighting = &self.scene.lighting;
        if (!std.mem.eql(f32, &lighting.lightPos, &lightPosBefore)) {
            cube.position = Vec3.fromArray(lighting.lightPos); // the slider moved the light
        } else {
            lighting.lightPos = cube.position.toArray(); // the gizmo (or nothing) moved the cube
        }
    }

    /// Loads a .gltf/.glb and adds it to the scene, named after the file ("Duck.gltf" -> "Duck").
    /// The renderer uploads it to the GPU on the next frame.
    pub fn addModelFromFile(self: *Engine, path: [:0]const u8) !ObjectId {
        const model = try modelLoader.loadModel(self.allocator, path);
        errdefer model.deinit(self.allocator); // addObject only takes ownership on success
        return self.scene.addObject(std.fs.path.stem(path), model.mesh, .default, model.baseColor, .default);
    }

    /// Starts simulating an object. Set its transform first.
    pub fn enablePhysics(self: *Engine, id: ObjectId, kind: BodyKind) void {
        const object = self.scene.getObject(id);
        object.physics = kind;
        object.transformDirty = true; // sendEdits() creates the body
    }

    /// Main thread -> physics: (re)creates the body of every object that was edited.
    fn sendEdits(self: *Engine) void {
        for (self.scene.objects.items, 0..) |*object, i| {
            if (!object.transformDirty) continue;
            const kind = object.physics orelse {
                object.transformDirty = false;
                continue;
            };
            const t = object.transform;
            const sent = self.shared.commands.push(.{ .spawn = .{
                .id = @intCast(i),
                .kind = kind,
                .at = .{ .pos = t.position.toArray(), .rot = t.toQuat() },
                .center = object.bounds.center().mul(t.scale).toArray(),
                .half = object.bounds.extents().mul(t.scale).toArray(),
            } });
            if (sent) object.transformDirty = false; // queue full: try again next frame
        }
    }

    /// Physics -> main thread: moves the objects to where their bodies are now.
    fn applySnapshot(self: *Engine) void {
        const snapshot = self.shared.snapshots.latest();
        const alpha = snapshot.alpha(internals.ticks(), physics.stepTicks());
        for (snapshot.slice()) |body| {
            if (self.debugUi.isDragging(body.id)) continue; // the mouse is in charge
            const object = self.scene.getObject(body.id);
            if (object.transformDirty) continue; // an edit is still waiting to be sent

            const prev = Vec3.fromArray(body.prev.pos);
            object.transform.position = prev.lerp(Vec3.fromArray(body.curr.pos), alpha);
            object.transform.setQuat(nlerp(body.prev.rot, body.curr.rot, alpha));
        }
    }

    /// Blends two rotations. Accurate enough for the small change in one physics step.
    fn nlerp(a: [4]f32, b: [4]f32, t: f32) [4]f32 {
        const va: @Vector(4, f32) = a;
        var vb: @Vector(4, f32) = b;
        if (@reduce(.Add, va * vb) < 0) vb = -vb; // q and -q are the same rotation: take the short way
        const r = va + (vb - va) * @as(@Vector(4, f32), @splat(t));
        return r / @as(@Vector(4, f32), @splat(@sqrt(@reduce(.Add, r * r))));
    }

    pub fn render(self: *Engine) !void {
        const dt = self.frameTime();
        self.cameraController.update(&self.scene.camera, dt);

        self.applySnapshot(); // before the UI, so the UI edits what is on screen

        // UI is built between beginUi() and drawFrame()
        const lightPosBefore = self.scene.lighting.lightPos;
        self.renderer.beginUi();
        try self.debugUi.draw(&self.scene, &self.cameraController, self.window, dt, self.renderer.gpuFrameMs());
        self.syncLightCube(lightPosBefore); // before any new object is added (getObject pointers)
        self.sendEdits();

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
            self.window.triggerClose();
            return;
        }

        // 4. Send to DebugUI
        _ = self.debugUi.handleEvent(event);

        // 4. Camera
        if (self.cameraController.handleEvent(event)) return;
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
