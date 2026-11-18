const std = @import("std");
const c = @import("c");
const Scene = @import("scene.zig").Scene;
const Object = @import("scene.zig").Object;
const CameraController = @import("cameraController.zig").CameraController;

/// The debug windows and the input questions about them. Owned by the Engine so it
/// can reach anything (scene, camera controller, ...); the Vulkan/Win32 side of
/// ImGui lives in the Renderer (debug.zig).
/// Frame order: Renderer.beginUi() -> DebugUi.draw() -> Renderer.drawFrame().
pub const DebugUi = struct {
    fn showObjectProps(self: *DebugUi, obj: *Object) void {
        _ = self;
        if (c.ImGui_TreeNode(obj.name.ptr)) {
            const t = &obj.transform;
            _ = c.ImGui_DragFloat3Ex("Position", &t.position, 0.05, 0, 0, "%.2f", 0);

            // Stored in radians, edited in degrees
            var degrees: [3]f32 = undefined;
            for (&degrees, t.rotation) |*d, r| d.* = std.math.radiansToDegrees(r);
            if (c.ImGui_DragFloat3Ex("Rotation", &degrees, 1.0, 0, 0, "%.0f deg", 0)) {
                for (&t.rotation, degrees) |*r, d| r.* = std.math.degreesToRadians(d);
            }

            _ = c.ImGui_DragFloat3Ex("Scale", &t.scale, 0.01, 0.01, 100, "%.2f", 0);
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

    pub fn draw(self: *DebugUi, scene: *Scene, controller: *CameraController) void {
        _ = c.ImGui_Begin("Engine:", null, 0);
        if (c.ImGui_TreeNode("Objects")) {
            c.ImGui_Text("Objects: %d", @as(c_int, @intCast(scene.objects.items.len)));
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
        c.ImGui_End();
    }
};
