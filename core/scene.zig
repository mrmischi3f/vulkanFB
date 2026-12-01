const std = @import("std");
const matrix = @import("../math/matrix.zig");
const Vertex = @import("vertex.zig").Vertex;
const Vec3 = @import("../math/vector.zig").Vec3;

// The scene is plain data: no Vulkan in here. The Renderer reads it every frame
// and uploads the mesh of any object it hasn't seen yet.

pub const ObjectId = usize;

/// CPU-side geometry, owned by the object it belongs to.
/// Both slices must be allocated with the scene's allocator.
pub const Mesh = struct {
    vertices: []Vertex,
    indices: []u32,

    pub fn deinit(self: Mesh, allocator: std.mem.Allocator) void {
        allocator.free(self.vertices);
        allocator.free(self.indices);
    }
};

/// CPU-side RGBA8 image (width * height * 4 bytes), owned by the object it belongs to.
/// `pixels` must be allocated with the scene's allocator.
pub const Image = struct {
    pixels: []u8,
    width: u32,
    height: u32,

    pub fn deinit(self: Image, allocator: std.mem.Allocator) void {
        allocator.free(self.pixels);
    }
};

/// Where an object is, as readable values; toMatrix() builds the model matrix
/// when drawing. Rotation is in radians around X, Y and Z, applied Z first, then X,
/// then Y (so rotation.y is the yaw, like the camera's).
pub const Transform = struct {
    position: Vec3 = .zero,
    rotation: Vec3 = .zero,
    scale: Vec3 = .one,

    pub const default: Transform = .{
        .position = .zero,
        .rotation = .zero,
        .scale = .one,
    };

    pub fn toMatrix(self: Transform) matrix.Mat4 {
        const t = matrix.translate(self.position.x, self.position.y, self.position.z);
        const r = matrix.mul(
            matrix.rotY(self.rotation.y),
            matrix.mul(matrix.rotX(self.rotation.x), matrix.rotZ(self.rotation.z)),
        );
        const s = matrix.scale(self.scale.x, self.scale.y, self.scale.z);
        return matrix.mul(t, matrix.mul(r, s));
    }
};

/// One thing to draw: its geometry and where it is.
pub const Object = struct {
    name: [:0]const u8, // owned by the scene (addObject copies it); zero-terminated for ImGui
    mesh: Mesh,
    texture: ?Image = null, // base colour; null draws plain white
    transform: Transform,
};

/// Copied to the GPU as push constants: must match the block in frag.glsl.
/// Each vec3 is paired with a float so both sides agree on the layout
/// (GLSL starts every vec3 on a 16-byte boundary).
pub const Lighting = extern struct {
    ambientColor: [3]f32,
    ambientStrength: f32,
    lightPos: [3]f32,
    specularStrength: f32,
    viewPos: [3]f32, // camera position: filled in by the renderer every frame
    shininess: f32, // higher = smaller, sharper highlight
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
    lighting: Lighting = .{
        .ambientColor = .{ 1.0, 1.0, 1.0 },
        .ambientStrength = 0.1,
        .lightPos = .{ 2.0, 3.0, 3.0 },
        .specularStrength = 0.5,
        .viewPos = .{ 0, 0, 0 },
        .shininess = 32.0,
    },

    pub fn init(alloc: std.mem.Allocator) Scene {
        return .{ .allocator = alloc };
    }

    pub fn deinit(self: *Scene) void {
        for (self.objects.items) |object| {
            self.allocator.free(object.name);
            object.mesh.deinit(self.allocator);
            if (object.texture) |image| image.deinit(self.allocator);
        }
        self.objects.deinit(self.allocator);
    }

    /// Copies the geometry, so the caller's slices don't need to outlive the scene.
    pub fn constructObject(self: *Scene, name: []const u8, vertices: []const Vertex, indices: []const u32) !ObjectId {
        const ownedVertices = try self.allocator.dupe(Vertex, vertices);
        errdefer self.allocator.free(ownedVertices);
        const ownedIndices = try self.allocator.dupe(u32, indices);
        errdefer self.allocator.free(ownedIndices);

        return self.addObject(name, .{ .vertices = ownedVertices, .indices = ownedIndices }, null, .default);
    }

    /// Copies `name`. Takes ownership of `mesh` and `texture` (they must come from
    /// self.allocator) only on success: if this returns an error, the caller still owns them.
    pub fn addObject(self: *Scene, name: []const u8, mesh: Mesh, texture: ?Image, transform: Transform) !ObjectId {
        const ownedName = try self.allocator.dupeSentinel(u8, name, 0);
        errdefer self.allocator.free(ownedName);
        try self.objects.append(self.allocator, .{
            .name = ownedName,
            .mesh = mesh,
            .texture = texture,
            .transform = transform,
        });
        return self.objects.items.len - 1;
    }

    /// The pointer is only valid until the next addObject (the list may reallocate).
    pub fn getObject(self: *Scene, id: ObjectId) *Object {
        return &self.objects.items[id];
    }
};
