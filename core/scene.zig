const std = @import("std");
const matrix = @import("../math/matrix.zig");
const Vertex = @import("vertex.zig").Vertex;

// The scene is plain data: no Vulkan in here. The Renderer reads it every frame
// and uploads the mesh of any object it hasn't seen yet.

pub const ObjectId = usize;

/// CPU-side geometry, owned by the object it belongs to.
pub const Mesh = struct {
    vertices: []Vertex,
    indices: []u16,
};

/// Where an object is, as readable values; toMatrix() builds the model matrix
/// when drawing. Rotation is in radians around X, Y and Z, applied Z first, then X,
/// then Y (so rotation[1] is the yaw, like the camera's).
pub const Transform = struct {
    position: [3]f32 = .{ 0, 0, 0 },
    rotation: [3]f32 = .{ 0, 0, 0 },
    scale: [3]f32 = .{ 1, 1, 1 },

    /// translate * rotate * scale: scale first, then rotate, then move.
    pub fn toMatrix(self: *const Transform) matrix.Mat4 {
        const p = self.position;
        const r = self.rotation;
        const s = self.scale;
        const rotation = matrix.mul(matrix.rotY(r[1]), matrix.mul(matrix.rotX(r[0]), matrix.rotZ(r[2])));
        return matrix.mul(matrix.translate(p[0], p[1], p[2]), matrix.mul(rotation, matrix.scale(s[0], s[1], s[2])));
    }
};

/// One thing to draw: its geometry and where it is.
pub const Object = struct {
    name: [:0]const u8, // zero-terminated so it can go straight to ImGui
    mesh: Mesh,
    transform: Transform,
};

/// Right-handed, Y up. At yaw = pitch = 0 it looks down -Z.
/// Positive yaw turns left, positive pitch looks up (both in radians).
pub const Camera = struct {
    position: [3]f32 = .{ 0, 0, 5 },
    yaw: f32 = 0,
    pitch: f32 = 0,
    fovY: f32 = std.math.degreesToRadians(60.0),
    near: f32 = 0.1,
    far: f32 = 100.0,

    /// The camera is placed with translate(position) * rotY(yaw) * rotX(pitch);
    /// the view matrix is the inverse of that.
    pub fn viewMatrix(self: *const Camera) matrix.Mat4 {
        const p = self.position;
        return matrix.mul(
            matrix.rotX(-self.pitch),
            matrix.mul(matrix.rotY(-self.yaw), matrix.translate(-p[0], -p[1], -p[2])),
        );
    }

    /// Unit vector the camera is looking along.
    pub fn forward(self: *const Camera) [3]f32 {
        return .{
            -@sin(self.yaw) * @cos(self.pitch),
            @sin(self.pitch),
            -@cos(self.yaw) * @cos(self.pitch),
        };
    }

    /// Unit vector to the camera's right, kept level with the ground.
    pub fn right(self: *const Camera) [3]f32 {
        return .{ @cos(self.yaw), 0, -@sin(self.yaw) };
    }
};

pub const Scene = struct {
    allocator: std.mem.Allocator,
    objects: std.ArrayList(Object) = .empty,
    camera: Camera = .{},

    pub fn init(alloc: std.mem.Allocator) Scene {
        return .{ .allocator = alloc };
    }

    pub fn deinit(self: *Scene) void {
        for (self.objects.items) |object| {
            self.allocator.free(object.mesh.vertices);
            self.allocator.free(object.mesh.indices);
        }
        self.objects.deinit(self.allocator);
    }

    /// Copies the geometry, so the caller's slices don't need to outlive the scene.
    pub fn addObject(self: *Scene, name: [:0]const u8, vertices: []const Vertex, indices: []const u16, transform: Transform) !ObjectId {
        const ownedVertices = try self.allocator.dupe(Vertex, vertices);
        errdefer self.allocator.free(ownedVertices);
        const ownedIndices = try self.allocator.dupe(u16, indices);
        errdefer self.allocator.free(ownedIndices);

        try self.objects.append(self.allocator, .{
            .name = name,
            .mesh = .{ .vertices = ownedVertices, .indices = ownedIndices },
            .transform = transform,
        });
        return self.objects.items.len - 1;
    }

    /// The pointer is only valid until the next addObject (the list may reallocate).
    pub fn getObject(self: *Scene, id: ObjectId) *Object {
        return &self.objects.items[id];
    }
};
