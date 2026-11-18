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

/// One thing to draw: its geometry and where it is.
pub const Object = struct {
    mesh: Mesh,
    transform: matrix.Mat4,
};

pub const Camera = struct {
    view: matrix.Mat4 = matrix.translate(0, 0, -5),
    fovY: f32 = std.math.degreesToRadians(60.0),
    near: f32 = 0.1,
    far: f32 = 100.0,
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
    pub fn addObject(self: *Scene, vertices: []const Vertex, indices: []const u16, transform: matrix.Mat4) !ObjectId {
        const ownedVertices = try self.allocator.dupe(Vertex, vertices);
        errdefer self.allocator.free(ownedVertices);
        const ownedIndices = try self.allocator.dupe(u16, indices);
        errdefer self.allocator.free(ownedIndices);

        try self.objects.append(self.allocator, .{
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
