const std = @import("std");
const Event = @import("events/event.zig").Event;
const KeyCode = @import("events/keycodes.zig").KeyCode;
const Camera = @import("scene.zig").Camera;

/// Fly camera:
///   W/S forward/back, A/D strafe, Space/Ctrl up/down, arrows turn, hold Shift to go faster,
///   hold the right mouse button and drag to look around.
/// Events only record input (held keys, mouse movement); update() applies it to the
/// camera once per frame. Key movement is scaled by the frame time so its speed doesn't
/// depend on the frame rate; mouse movement isn't, it's already a distance.
pub const CameraController = struct {
    moveSpeed: f32 = 3.0, // units per second
    turnSpeed: f32 = std.math.degreesToRadians(90.0), // radians per second
    fastMultiplier: f32 = 4.0,
    mouseSensitivity: f32 = 0.003, // radians per pixel
    held: std.StaticBitSet(256) = .empty,

    // Mouse look: active while the right button is held
    looking: bool = false,
    lastMouse: struct { x: i16, y: i16 } = .{ .x = 0, .y = 0 },
    // Turning from mouse moves since the last update()
    pendingYaw: f32 = 0,
    pendingPitch: f32 = 0,

    const maxPitch = std.math.degreesToRadians(89.0);

    const boundKeys = [_]KeyCode{
        .W, .A, .S, .D, .SPACE, .CONTROL, .SHIFT, .LEFT, .RIGHT, .UP, .DOWN,
    };

    /// Returns true if the event was used, so it shouldn't propagate further.
    pub fn handleEvent(self: *CameraController, event: Event) bool {
        switch (event) {
            .key_down => |key| {
                if (!isBound(key)) return false;
                self.held.set(@intFromEnum(key));
                return true;
            },
            .key_up => |key| {
                if (!isBound(key)) return false;
                self.held.unset(@intFromEnum(key));
                return true;
            },
            .right_button_down => |pos| {
                self.looking = true;
                self.lastMouse = .{ .x = pos.x, .y = pos.y };
                return true;
            },
            .right_button_up => {
                self.looking = false;
                return true;
            },
            .mouse_move => |pos| {
                if (!self.looking) return false;
                const dx: f32 = @floatFromInt(@as(i32, pos.x) - self.lastMouse.x);
                const dy: f32 = @floatFromInt(@as(i32, pos.y) - self.lastMouse.y);
                self.lastMouse = .{ .x = pos.x, .y = pos.y };
                // Mouse right turns right (negative yaw); mouse down (y grows) looks down
                self.pendingYaw -= dx * self.mouseSensitivity;
                self.pendingPitch -= dy * self.mouseSensitivity;
                return true;
            },
            // Key-ups go to whichever window has focus, so after Alt-Tab we'd never
            // see them: forget everything. Not consumed, others may care too.
            .focus_lost => {
                self.held = .empty;
                self.looking = false;
                return false;
            },
            else => return false,
        }
    }

    pub fn update(self: *CameraController, camera: *Camera, dt: f32) void {
        const boost: f32 = if (self.isHeld(.SHIFT)) self.fastMultiplier else 1.0;
        const step = self.moveSpeed * boost * dt;

        const forwardAxis = self.axis(.W, .S);
        const rightAxis = self.axis(.D, .A);
        const upAxis = self.axis(.SPACE, .CONTROL);

        const f = camera.forward();
        const r = camera.right();
        for (0..3) |i| {
            camera.position[i] += (f[i] * forwardAxis + r[i] * rightAxis) * step;
        }
        camera.position[1] += upAxis * step; // world up, whatever the camera is looking at

        // Positive yaw turns left, positive pitch looks up (see Camera)
        camera.yaw += self.axis(.LEFT, .RIGHT) * self.turnSpeed * dt + self.pendingYaw;
        camera.pitch += self.axis(.UP, .DOWN) * self.turnSpeed * dt + self.pendingPitch;
        self.pendingYaw = 0;
        self.pendingPitch = 0;
        camera.pitch = std.math.clamp(camera.pitch, -maxPitch, maxPitch);
    }

    fn isHeld(self: *const CameraController, key: KeyCode) bool {
        return self.held.isSet(@intFromEnum(key));
    }

    /// +1 if only `positive` is held, -1 if only `negative`, 0 if neither or both.
    fn axis(self: *const CameraController, positive: KeyCode, negative: KeyCode) f32 {
        var value: f32 = 0;
        if (self.isHeld(positive)) value += 1;
        if (self.isHeld(negative)) value -= 1;
        return value;
    }

    fn isBound(key: KeyCode) bool {
        return std.mem.indexOfScalar(KeyCode, &boundKeys, key) != null;
    }
};
