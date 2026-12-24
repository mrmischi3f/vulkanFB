const std = @import("std");
const c = @import("c");
const Scene = @import("scene.zig").Scene;
const Object = @import("scene.zig").Object;
const Transform = @import("scene.zig").Transform;
const Material = @import("scene.zig").Material;
const Image = @import("scene.zig").Image;
const matrix = @import("../math/matrix.zig");
const Vec3 = @import("../math/vector.zig").Vec3;
const Event = @import("events/event.zig").Event;
const CameraController = @import("cameraController.zig").CameraController;
const Window = @import("../window.zig").Window;
const Ray = @import("aabb.zig").Ray;

/// The debug windows and the input questions about them. Owned by the Engine so it
/// can reach anything (scene, camera controller, ...); the Vulkan/Win32 side of
/// ImGui lives in the Renderer (debug.zig).
/// Frame order: Renderer.beginUi() -> DebugUi.draw() -> Renderer.drawFrame().
///
pub const DebugUi = struct {
    // Recent frame times in ms, a ring buffer for the graph
    frameTimes: [120]f32 = @splat(0),
    frameTimeIndex: usize = 0,
    gpuTimes: [120]f32 = @splat(0),
    // Path picked with "Add Obj", waiting for the Engine to load it (see takeModelRequest)
    modelRequest: ?[:0]u8 = null,
    // Gizmo: which object it edits (index into scene.objects) and how
    selected: ?usize = null,
    gizmoOperation: c.GizmoOperation = c.GIZMO_TRANSLATE,
    gizmoLocal: bool = false,
    gizmoDrawn: bool = false, // last frame had a gizmo on screen

    windowPtr: ?*Window = null,
    scenePtr: ?*Scene = null,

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

    fn showObjectProps(self: *DebugUi, obj: *Object, index: usize) void {
        const isSelected = self.selected == index;
        const open = c.ImGui_TreeNodeEx(obj.name.ptr, if (isSelected) c.ImGuiTreeNodeFlags_Selected else 0);
        // Clicking the name selects the object for the gizmo
        if (c.ImGui_IsItemClicked()) self.selected = index;
        if (open) {
            if (self.showTransform(&obj.transform)) obj.transformDirty = true;
            if (self.showMaterial(&obj.material)) obj.materialDirty = true;
            c.ImGui_TreePop();
        }
    }

    fn showTransform(self: *DebugUi, t: *Transform) bool {
        _ = self;
        var changed = false;
        c.ImGui_Text("Transform");
        changed = c.ImGui_DragFloat3Ex("Position", &t.position.x, 0.05, 0, 0, "%.2f", 0);

        // Stored in radians, edited in degrees
        var degrees = t.rotation.toArray();
        for (&degrees) |*d| d.* = std.math.radiansToDegrees(d.*);
        if (c.ImGui_DragFloat3Ex("Rotation", &degrees, 1.0, 0, 0, "%.0f deg", 0)) {
            for (&degrees) |*d| d.* = std.math.degreesToRadians(d.*);
            t.rotation = Vec3.fromArray(degrees);
            changed = true;
        }

        changed = c.ImGui_DragFloat3Ex("Scale", &t.scale.x, 0.01, 0.01, 100, "%.2f", 0) or changed;
        return changed;
    }

    /// Returns true if any value changed, so the caller can upload the material again.
    fn showMaterial(self: *DebugUi, m: *Material) bool {
        _ = self;
        var changed = false;
        c.ImGui_Text("Material");
        changed = c.ImGui_ColorEdit4("Albedo", &m.albedo.x, 0) or changed;
        changed = c.ImGui_ColorEdit3("Specular", &m.specular.x, 0) or changed;
        // Logarithmic: the interesting range is 2..256
        changed = c.ImGui_SliderFloatEx("Shininess", &m.shininess, 2.0, 256.0, "%.0f", c.ImGuiSliderFlags_Logarithmic) or changed;
        return changed;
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
        if (c.ImGui_GetCurrentContext() == null) return false;
        if (c.ImGui_GetIO().*.WantCaptureMouse) return true;
        // ImGuizmo draws outside any ImGui window, so ImGui doesn't count it: ask it directly
        return self.gizmoDrawn and (c.cImGuizmo_IsOver() or c.cImGuizmo_IsUsing());
    }

    /// True while the gizmo is dragging this object.
    pub fn isDragging(self: *const DebugUi, index: usize) bool {
        return self.gizmoDrawn and self.selected == index and c.cImGuizmo_IsUsing();
    }

    fn showGizmoControls(self: *DebugUi) void {
        if (self.selected == null) {
            c.ImGui_TextDisabled("Click an object's name to show its gizmo");
            return;
        }
        if (c.ImGui_RadioButton("Move", self.gizmoOperation == c.GIZMO_TRANSLATE)) self.gizmoOperation = c.GIZMO_TRANSLATE;
        c.ImGui_SameLine();
        if (c.ImGui_RadioButton("Rotate", self.gizmoOperation == c.GIZMO_ROTATE)) self.gizmoOperation = c.GIZMO_ROTATE;
        c.ImGui_SameLine();
        if (c.ImGui_RadioButton("Scale", self.gizmoOperation == c.GIZMO_SCALE)) self.gizmoOperation = c.GIZMO_SCALE;
        _ = c.ImGui_Checkbox("Local axes", &self.gizmoLocal);
        c.ImGui_SameLine();
        if (c.ImGui_Button("Deselect")) self.selected = null;
    }

    /// Draws the gizmo over the whole window for the selected object and writes any drag
    /// back into its Transform.
    fn drawGizmo(self: *DebugUi, scene: *Scene) void {
        self.gizmoDrawn = false;
        const index = self.selected orelse return;
        if (index >= scene.objects.items.len) {
            self.selected = null;
            return;
        }
        const io = c.ImGui_GetIO();
        const width = io.*.DisplaySize.x;
        const height = io.*.DisplaySize.y;
        if (width <= 0 or height <= 0) return; // minimized

        const view = scene.camera.viewMatrix();
        var proj = matrix.perspective(scene.camera.fovY, width / height, scene.camera.near, scene.camera.far);
        // Our projection flips Y for Vulkan's Y-down clip space. ImGuizmo expects OpenGL's
        // Y-up, so undo the flip for it (rendering keeps the original).
        proj[1][1] = -proj[1][1];

        // ImGuizmo only scales along the object's own axes
        const mode: c.GizmoMode = if (self.gizmoLocal or self.gizmoOperation == c.GIZMO_SCALE) c.GIZMO_LOCAL else c.GIZMO_WORLD;

        const object = &scene.objects.items[index];
        var model = object.transform.toMatrix();
        c.cImGuizmo_SetForegroundDrawList();
        c.cImGuizmo_SetRect(0, 0, width, height);
        if (c.cImGuizmo_Manipulate(@ptrCast(&view), @ptrCast(&proj), self.gizmoOperation, mode, @ptrCast(&model))) {
            object.transform = Transform.fromMatrix(model);
        }
        // Every frame of the drag, not only when it moved: this holds the body in place
        if (c.cImGuizmo_IsUsing()) object.transformDirty = true;
        self.gizmoDrawn = true;
    }

    /// dt: seconds since the previous frame
    pub fn draw(self: *DebugUi, scene: *Scene, controller: *CameraController, window: *Window, dt: f32, gpuMs: ?f32) !void {
        c.cImGuizmo_BeginFrame(); // after ImGui's NewFrame (Renderer.beginUi), before any gizmo
        _ = c.ImGui_Begin("Sindic Engine:", null, 0);
        self.showPerformance(dt, gpuMs);
        if (c.ImGui_Button("Save Scene")) {
            try scene.serializeScene("scenes/scene.snd");
        }
        if (c.ImGui_TreeNode("Objects")) {
            c.ImGui_Text("Objects: %d", @as(c_int, @intCast(scene.objects.items.len)));
            if (c.ImGui_Button("Add Obj")) {
                // No `try`: a failed or cancelled dialog must not take the whole frame down
                if (window.openFiles(scene.allocator, "Open GLTF")) |filename| {
                    // The Engine loads it right after the UI is built
                    if (self.modelRequest) |old| scene.allocator.free(old);
                    self.modelRequest = filename;
                } else |err| switch (err) {
                    error.DialogCancelled => {}, // user closed the dialog: nothing to do
                    else => std.debug.print("[-] File dialog failed: {s}\n", .{@errorName(err)}),
                }
            }
            self.showGizmoControls();
            for (scene.objects.items, 0..) |*object, i| {
                // Objects can share a name: give each its own ImGui ID
                c.ImGui_PushIDInt(@intCast(i));
                self.showObjectProps(object, i);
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
            //_ = c.ImGui_SliderFloatEx("Shininess", &scene.lighting.shininess, 2.0, 256.0, "%.0f", c.ImGuiSliderFlags_Logarithmic);
            c.ImGui_TreePop();
        }
        c.ImGui_End();

        self.drawGizmo(scene);
    }

    fn mouseRay(self: *DebugUi, mouseX: f32, mouseY: f32) Ray {
        const width = @as(f32, @floatFromInt(self.windowPtr.?.width));
        const height = @as(f32, @floatFromInt(self.windowPtr.?.height));
        const camera = self.scenePtr.?.camera;

        const ndcX = 2.0 * mouseX / width - 1.0;
        const ndcY = 1.0 - 2.0 * mouseY / height;
        const tanHalf = @tan(camera.fovY * 0.5);

        const forward = Vec3.fromArray(camera.forward());
        const right = Vec3.fromArray(camera.right());
        const up = right.cross(forward);

        const dir = forward
            .addScaled(right, ndcX * tanHalf * (width / height))
            .addScaled(up, ndcY * tanHalf)
            .normalize();
        return .{ .origin = Vec3.fromArray(camera.position), .dir = dir };
    }

    fn pick(self: *DebugUi, ray: Ray) ?usize {
        const scene = self.scenePtr.?;
        var best: ?usize = null;
        var bestT = std.math.inf(f32);
        for (scene.objects.items, 0..) |object, i| {
            const box = object.bounds.transform(object.transform.toMatrix());
            if (box.intersectRay(ray)) |t| {
                if (t < bestT) {
                    bestT = t;
                    best = i;
                }
            }
        }
        return best;
    }

    pub fn handleEvent(self: *DebugUi, event: Event) bool {
        switch (event) {
            .left_button_down => |pos| {
                const ray = self.mouseRay(@floatFromInt(pos.x), @floatFromInt(pos.y));
                const objectId = self.pick(ray);
                if (objectId != null) {
                    self.selected = objectId;
                } else {
                    self.selected = null;
                }
                return true;
            },
            else => {
                return false;
            },
        }
    }
};
