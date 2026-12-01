const std = @import("std");
const c = @import("c");
const Scene = @import("scene.zig").Scene;
const Object = @import("scene.zig").Object;
const Vec3 = @import("../math/vector.zig").Vec3;
const CameraController = @import("cameraController.zig").CameraController;
const Window = @import("../window.zig").Window;

/// The debug windows and the input questions about them. Owned by the Engine so it
/// can reach anything (scene, camera controller, ...); the Vulkan/Win32 side of
/// ImGui lives in the Renderer (debug.zig).
/// Frame order: Renderer.beginUi() -> DebugUi.draw() -> Renderer.drawFrame().
pub const DebugUi = struct {
    // Recent frame times in ms, a ring buffer for the graph
    frameTimes: [120]f32 = @splat(0),
    frameTimeIndex: usize = 0,
    gpuTimes: [120]f32 = @splat(0),
    // Path picked with "Add Obj", waiting for the Engine to load it (see takeModelRequest)
    modelRequest: ?[:0]u8 = null,

    /// The file the user picked with "Add Obj" this frame, if any. The caller owns it
    /// (allocated with the scene's allocator) and must free it.
    pub fn takeModelRequest(self: *DebugUi) ?[:0]u8 {
        defer self.modelRequest = null;
        return self.modelRequest;
    }

    fn showPerformance(self: *DebugUi, dt: f32, gpuMs: ?f32) void {
        self.frameTimes[self.frameTimeIndex] = dt * 1000.0;
        self.gpuTimes[self.frameTimeIndex] = gpuMs orelse 0;
        self.frameTimeIndex = (self.frameTimeIndex + 1) % self.frameTimes.len;

        // ImGui's own estimate: a rolling average over the last 60 frames
        const fps = c.ImGui_GetIO().*.Framerate;
        c.ImGui_Text("%.1f FPS (%.2f ms/frame)", @as(f64, fps), @as(f64, 1000.0 / fps));

        // A single slow frame is a visible hitch even when the average looks fine
        var worst: f32 = 0;
        for (self.frameTimes) |ms| worst = @max(worst, ms);
        var overlay: [32]u8 = undefined;
        const text = std.mem.printSentinel(&overlay, "worst {d:.2} ms", .{worst}, 0) catch "";
        // Scale 0-50 ms: a 60 Hz frame sits a third of the way up, a missed refresh at two thirds
        c.ImGui_PlotLinesEx(
            "##frameTimes",
            &self.frameTimes,
            self.frameTimes.len,
            @intCast(self.frameTimeIndex), // oldest sample first
            text.ptr,
            0,
            50,
            .{ .x = 0, .y = 60 },
            @sizeOf(f32),
        );

        // What the GPU actually spends per frame. With vsync the frame time above is
        // always ~16.7 ms; this shows how much of that is real work.
        if (gpuMs) |ms| {
            var gpuWorst: f32 = 0;
            for (self.gpuTimes) |t| gpuWorst = @max(gpuWorst, t);
            c.ImGui_Text("GPU: %.3f ms (worst %.3f ms)", @as(f64, ms), @as(f64, gpuWorst));
            c.ImGui_PlotLinesEx(
                "##gpuTimes",
                &self.gpuTimes,
                self.gpuTimes.len,
                @intCast(self.frameTimeIndex),
                null,
                0,
                std.math.floatMax(f32), // auto-scale: GPU times are far below a frame
                .{ .x = 0, .y = 40 },
                @sizeOf(f32),
            );
        } else {
            c.ImGui_Text("GPU: n/a");
        }
    }

    fn showObjectProps(self: *DebugUi, obj: *Object) void {
        _ = self;
        if (c.ImGui_TreeNode(obj.name.ptr)) {
            const t = &obj.transform;
            // Vec3 is an extern struct (3 packed floats), so &v.x is a float[3] for ImGui
            _ = c.ImGui_DragFloat3Ex("Position", &t.position.x, 0.05, 0, 0, "%.2f", 0);

            // Stored in radians, edited in degrees
            var degrees = t.rotation.toArray();
            for (&degrees) |*d| d.* = std.math.radiansToDegrees(d.*);
            if (c.ImGui_DragFloat3Ex("Rotation", &degrees, 1.0, 0, 0, "%.0f deg", 0)) {
                for (&degrees) |*d| d.* = std.math.degreesToRadians(d.*);
                t.rotation = Vec3.fromArray(degrees);
            }

            _ = c.ImGui_DragFloat3Ex("Scale", &t.scale.x, 0.01, 0.01, 100, "%.2f", 0);
            c.ImGui_TreePop();
        }
    }

    /// True while ImGui is using the keyboard (e.g. typing in a text field):
    /// the app should ignore key presses then.
    pub fn wantsKeyboard(self: *const DebugUi) bool {
        _ = self;
        if (c.ImGui_GetCurrentContext() == null) return false;
        return c.ImGui_GetIO().*.WantCaptureKeyboard;
    }

    /// True while the mouse is over an ImGui window or dragging one of its widgets:
    /// the app should ignore mouse clicks then.
    pub fn wantsMouse(self: *const DebugUi) bool {
        _ = self;
        if (c.ImGui_GetCurrentContext() == null) return false;
        return c.ImGui_GetIO().*.WantCaptureMouse;
    }

    /// dt: seconds since the previous frame
    pub fn draw(self: *DebugUi, scene: *Scene, controller: *CameraController, window: *Window, dt: f32, gpuMs: ?f32) !void {
        _ = c.ImGui_Begin("Engine:", null, 0);
        self.showPerformance(dt, gpuMs);
        if (c.ImGui_TreeNode("Objects")) {
            c.ImGui_Text("Objects: %d", @as(c_int, @intCast(scene.objects.items.len)));
            if (c.ImGui_Button("Add Obj")) {
                // No `try`: a failed or cancelled dialog must not take the whole frame down
                if (window.*.openFiles(scene.allocator, "Open GLTF")) |filename| {
                    // The Engine loads it right after the UI is built
                    if (self.modelRequest) |old| scene.allocator.free(old);
                    self.modelRequest = filename;
                } else |err| switch (err) {
                    error.FILE_DIALOG_CANCEL => {}, // user closed the dialog: nothing to do
                    else => std.debug.print("[-] File dialog failed: {s}\n", .{@errorName(err)}),
                }
            }
            for (scene.objects.items, 0..) |*object, i| {
                // Objects can share a name: give each its own ImGui ID
                c.ImGui_PushIDInt(@intCast(i));
                self.showObjectProps(object);
                c.ImGui_PopID();
            }
            c.ImGui_TreePop();
        }
        if (c.ImGui_TreeNode("Camera")) {
            _ = c.ImGui_DragFloat3Ex("Position", &scene.camera.position, 0.05, 0, 0, "%.2f", 0);
            _ = c.ImGui_SliderAngle("Yaw", &scene.camera.yaw);
            _ = c.ImGui_SliderAngleEx("Pitch", &scene.camera.pitch, -89, 89, "%.0f deg", 0);
            _ = c.ImGui_SliderFloatEx("Move speed", &controller.moveSpeed, 0.5, 20, "%.1f u/s", 0);
            _ = c.ImGui_SliderFloatEx("Mouse sensitivity", &controller.mouseSensitivity, 0.0005, 0.01, "%.4f", 0);
            c.ImGui_TreePop();
        }
        if (c.ImGui_TreeNode("Lighting")) {
            _ = c.ImGui_SliderFloatEx("AL Strength", &scene.lighting.ambientStrength, 0.0, 1.0, "%.2f", 0);
            if (c.ImGui_TreeNode("AL color")) {
                _ = c.ImGui_ColorPicker3("AL color", &scene.lighting.ambientColor, 0);
                c.ImGui_TreePop();
            }
            _ = c.ImGui_DragFloat3Ex("Light Pos", &scene.lighting.lightPos, 0.05, 0, 0, "%.2f", 0);
            _ = c.ImGui_SliderFloatEx("Specular", &scene.lighting.specularStrength, 0.0, 2.0, "%.2f", 0);
            // Logarithmic: the interesting range is 2..256, linear would cram it into the left edge
            _ = c.ImGui_SliderFloatEx("Shininess", &scene.lighting.shininess, 2.0, 256.0, "%.0f", c.ImGuiSliderFlags_Logarithmic);
            c.ImGui_TreePop();
        }
        c.ImGui_End();
    }
};
