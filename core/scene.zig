const std = @import("std");
const BodyKind = @import("threading/shared.zig").BodyKind;
const AABB = @import("aabb.zig").Aabb;
const matrix = @import("../math/matrix.zig");
const Serializer = @import("../serialization/serializer.zig").Serializer;
const Skybox = @import("skybox.zig").Skybox;
const Vertex = @import("vertex.zig").Vertex;
const Vec3 = @import("../math/vector.zig").Vec3;
const Vec4 = @import("../math/vector.zig").Vec4;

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
    channels: u32 = 0,

    pub const empty: Image = .{
        .pixels = undefined,
        .width = 0,
        .height = 0,
        .channels = 0,
    };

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

    /// The rotation as a quaternion (xyzw), in the same Y * X * Z order as toMatrix().
    pub fn toQuat(self: Transform) [4]f32 {
        const sx = @sin(self.rotation.x * 0.5);
        const cx = @cos(self.rotation.x * 0.5);
        const sy = @sin(self.rotation.y * 0.5);
        const cy = @cos(self.rotation.y * 0.5);
        const sz = @sin(self.rotation.z * 0.5);
        const cz = @cos(self.rotation.z * 0.5);
        return .{
            cy * sx * cz + sy * cx * sz,
            sy * cx * cz - cy * sx * sz,
            cy * cx * sz - sy * sx * cz,
            cy * cx * cz + sy * sx * sz,
        };
    }

    /// Sets the rotation from a unit quaternion (xyzw). Position and scale are kept.
    pub fn setQuat(self: *Transform, q: [4]f32) void {
        const x, const y, const z, const w = q;
        var m = matrix.identity();
        m[0] = .{ 1 - 2 * (y * y + z * z), 2 * (x * y + w * z), 2 * (x * z - w * y), 0 };
        m[1] = .{ 2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x), 0 };
        m[2] = .{ 2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y), 0 };
        self.rotation = fromMatrix(m).rotation;
    }

    /// The inverse of toMatrix(): splits translate * rotY * rotX * rotZ * scale back into
    /// position, rotation and scale. Used to write gizmo edits back. Assumes positive
    /// scale and no shear (true for anything toMatrix or the gizmo produces).
    pub fn fromMatrix(m: matrix.Mat4) Transform {
        // Columns 0-2 are the rotated X/Y/Z axes, each stretched by that axis' scale
        const scale = Vec3.init(columnLength(m, 0), columnLength(m, 1), columnLength(m, 2));

        // Pure rotation R, as R[row][col] (Mat4 stores m[col][row])
        const R = struct {
            m: matrix.Mat4,
            s: [3]f32,
            fn at(self: @This(), row: usize, col: usize) f32 {
                return self.m[col][row] / @max(self.s[col], 1e-8);
            }
        }{ .m = m, .s = scale.toArray() };

        // R = rotY(y) * rotX(x) * rotZ(z) gives:
        //   R[1][2] = -sin(x)
        //   R[0][2] =  sin(y)cos(x),  R[2][2] = cos(y)cos(x)
        //   R[1][0] =  cos(x)sin(z),  R[1][1] = cos(x)cos(z)
        const sinX = -R.at(1, 2);
        var rotation: Vec3 = .zero;
        rotation.x = std.math.asin(std.math.clamp(sinX, -1.0, 1.0));
        if (@abs(sinX) < 0.9999) {
            rotation.y = std.math.atan2(R.at(0, 2), R.at(2, 2));
            rotation.z = std.math.atan2(R.at(1, 0), R.at(1, 1));
        } else {
            // Gimbal lock (x = +-90 deg): Y and Z turn around the same axis, only their
            // combination is known. Put it all in Y: with z = 0, R[0][0] = cos y, R[2][0] = -sin y
            rotation.y = std.math.atan2(-R.at(2, 0), R.at(0, 0));
            rotation.z = 0;
        }

        return .{
            .position = Vec3.init(m[3][0], m[3][1], m[3][2]),
            .rotation = rotation,
            .scale = scale,
        };
    }

    fn columnLength(m: matrix.Mat4, col: usize) f32 {
        return @sqrt(m[col][0] * m[col][0] + m[col][1] * m[col][1] + m[col][2] * m[col][2]);
    }
};

pub const Material = struct {
    albedo: Vec4,
    specular: Vec3,
    shininess: f32,

    pub const default: Material = .{
        .albedo = Vec4.init(1, 1, 1, 1),
        .specular = Vec3.init(0, 0, 0),
        .shininess = 32,
    };
};

/// One thing to draw: its geometry and where it is.
pub const Object = struct {
    name: [:0]const u8, // owned by the scene (addObject copies it); zero-terminated for ImGui
    mesh: Mesh,
    transform: Transform,
    material: Material,
    bounds: AABB = .empty,
    materialDirty: bool = false,
    texture: ?Image = null, // base colour; null draws plain white
    unlit: bool = false, // drawn at full brightness, ignoring the lights (e.g. the light's own marker)
    physics: ?BodyKind = null, // null: not simulated
    transformDirty: bool = false, // edited in the UI: the physics body must be recreated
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
};

/// Right-handed, Y up. At yaw = pitch = 0 it looks down -Z.
/// Positive yaw turns left, positive pitch looks up (both in radians).
pub const Camera = struct {
    position: [3]f32 = .{ 0, 2, 5 },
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
    io: std.Io,
    objects: std.ArrayList(Object) = .empty,
    camera: Camera = .{},
    skybox: ?Skybox = null,
    serializer: Serializer,
    lighting: Lighting = .{
        .ambientColor = .{ 1.0, 1.0, 1.0 },
        .ambientStrength = 0.1,
        .lightPos = .{ 2.0, 3.0, 3.0 },
        .specularStrength = 0.5,
        .viewPos = .{ 0, 0, 0 },
    },

    pub fn init(alloc: std.mem.Allocator, io: std.Io) Scene {
        return .{
            .allocator = alloc,
            .io = io,
            .serializer = .{
                .allocator = alloc,
                .io = io,
            },
        };
    }

    pub fn deinit(self: *Scene) void {
        for (self.objects.items) |object| {
            self.allocator.free(object.name);
            object.mesh.deinit(self.allocator);
            if (object.texture) |image| image.deinit(self.allocator);
        }
        self.objects.deinit(self.allocator);
        if (self.skybox) |*skybox| skybox.deinit();
    }

    /// Copies the geometry, so the caller's slices don't need to outlive the scene.
    pub fn constructObject(self: *Scene, name: []const u8, vertices: []const Vertex, indices: []const u32) !ObjectId {
        const ownedVertices = try self.allocator.dupe(Vertex, vertices);
        errdefer self.allocator.free(ownedVertices);
        const ownedIndices = try self.allocator.dupe(u32, indices);
        errdefer self.allocator.free(ownedIndices);

        return self.addObject(name, .{ .vertices = ownedVertices, .indices = ownedIndices }, .default, null, .default);
    }

    /// Copies `name`. Takes ownership of `mesh` and `texture` (they must come from
    /// self.allocator) only on success: if this returns an error, the caller still owns them.
    pub fn addObject(self: *Scene, name: []const u8, mesh: Mesh, material: Material, texture: ?Image, transform: Transform) !ObjectId {
        const ownedName = try self.allocator.dupeSentinel(u8, name, 0);
        errdefer self.allocator.free(ownedName);
        var object = Object{
            .name = ownedName,
            .mesh = mesh,
            .material = material,
            .texture = texture,
            .transform = transform,
        };

        var bounds = AABB.empty;
        for (object.mesh.vertices) |v| bounds = bounds.expand(Vec3.fromArray(v.pos));
        object.bounds = bounds;

        try self.objects.append(self.allocator, object);
        return self.objects.items.len - 1;
    }

    /// The pointer is only valid until the next addObject (the list may reallocate).
    pub fn getObject(self: *Scene, id: ObjectId) *Object {
        return &self.objects.items[id];
    }

    pub fn addSkybox(self: *Scene) !void {
        self.skybox = Skybox.create(self.allocator);
        try self.skybox.?.init("textures/skybox");
    }

    pub fn hasSkybox(self: Scene) bool {
        return self.skybox != null;
    }

    pub fn serializeScene(self: *Scene, path: [:0]const u8) !void {
        try self.serializer.serializeScene(self, path);
    }
};
