const std = @import("std");
const c = @import("c");
const Mesh = @import("scene.zig").Mesh;
const Image = @import("scene.zig").Image;
const Vertex = @import("vertex.zig").Vertex;
const matrix = @import("../math/matrix.zig");

pub const GltfError = error{
    DataTooShort,
    UnknownFormat,
    InvalidJson,
    InvalidGltf,
    InvalidOptions,
    FileNotFound,
    IoError,
    OutOfMemory,
    LegacyGltf,
    Unknown,
};

/// Turns a cgltf_result into a Zig error.
fn gltfCheck(result: c.cgltf_result) GltfError!void {
    return switch (result) {
        c.cgltf_result_success => {},
        c.cgltf_result_data_too_short => error.DataTooShort,
        c.cgltf_result_unknown_format => error.UnknownFormat,
        c.cgltf_result_invalid_json => error.InvalidJson,
        c.cgltf_result_invalid_gltf => error.InvalidGltf,
        c.cgltf_result_invalid_options => error.InvalidOptions,
        c.cgltf_result_file_not_found => error.FileNotFound,
        c.cgltf_result_io_error => error.IoError,
        c.cgltf_result_out_of_memory => error.OutOfMemory,
        c.cgltf_result_legacy_gltf => error.LegacyGltf,
        else => error.Unknown,
    };
}

const BuildError = std.mem.Allocator.Error || error{ TooManyVertices, InvalidGltf };

/// Loads a .gltf / .glb file and merges everything in its default scene into ONE mesh.
///
///  - Node transforms (including parents) are baked into the vertices, so the model
///    appears the way the artist placed it, not in raw mesh space.
///  - Indices are u32 (real models routinely exceed 65535 vertices). Mesh.indices must be
///    []u32 and the renderer must bind VK_INDEX_TYPE_UINT32.
///  - Missing normals are generated. Missing UVs become (0, 0).
///  - The base colour texture of the first textured material is decoded to RGBA8.
///  - Everything is CPU data: no GPU needed. The caller owns the result (Model.deinit).
pub fn loadModel(allocator: std.mem.Allocator, path: [:0]const u8) !Model {
    const options = std.mem.zeroes(c.cgltf_options);
    var data: [*c]c.cgltf_data = null;

    try gltfCheck(c.cgltf_parse_file(&options, path.ptr, &data));
    defer c.cgltf_free(data);
    try gltfCheck(c.cgltf_load_buffers(&options, data, path.ptr));
    try gltfCheck(c.cgltf_validate(data));

    var builder: Builder = .{ .allocator = allocator };
    errdefer builder.deinit();

    try builder.addScene(data);
    const mesh = try builder.finish();
    errdefer mesh.deinit(allocator);
    printSummary(path, mesh);

    return .{ .mesh = mesh, .baseColor = try loadBaseColor(allocator, data, path) };
}

/// What a glTF file contains, as CPU data. The Engine turns it into a scene Object.
pub const Model = struct {
    mesh: Mesh,
    baseColor: ?Image, // null if the model has no (loadable) base colour texture

    pub fn deinit(self: Model, allocator: std.mem.Allocator) void {
        self.mesh.deinit(allocator);
        if (self.baseColor) |image| image.deinit(allocator);
    }
};

const Builder = struct {
    allocator: std.mem.Allocator,
    vertices: std.ArrayList(Vertex) = .empty,
    indices: std.ArrayList(u32) = .empty,

    fn deinit(self: *Builder) void {
        self.vertices.deinit(self.allocator);
        self.indices.deinit(self.allocator);
    }

    /// Moves the data out into an owned Mesh. The builder is empty afterwards.
    fn finish(self: *Builder) !Mesh {
        if (self.vertices.items.len == 0 or self.indices.items.len == 0) return error.EmptyModel;
        const vertices = try self.vertices.toOwnedSlice(self.allocator);
        errdefer self.allocator.free(vertices);
        const indices = try self.indices.toOwnedSlice(self.allocator);
        return .{ .vertices = vertices, .indices = indices };
    }

    fn addScene(self: *Builder, data: *const c.cgltf_data) BuildError!void {
        if (data.scene != null or data.scenes_count > 0) {
            // Walk the default scene's node tree
            const scene: *const c.cgltf_scene = if (data.scene != null) data.scene else &data.scenes[0..1][0];
            for (span(scene.nodes, scene.nodes_count)) |node| try self.addNode(node);
        } else if (data.nodes_count > 0) {
            // No scene declared: treat every root node as part of the model
            for (span(data.nodes, data.nodes_count)) |*node| {
                if (node.parent == null) try self.addNode(node);
            }
        } else {
            // Bare meshes with no nodes at all
            for (span(data.meshes, data.meshes_count)) |*mesh| try self.addMesh(mesh, matrix.identity());
        }
    }

    fn addNode(self: *Builder, node: *const c.cgltf_node) BuildError!void {
        if (node.mesh != null) {
            var world: [16]f32 = undefined;
            c.cgltf_node_transform_world(node, &world); // includes all parents; column-major
            const m: *const matrix.Mat4 = @ptrCast(&world); // same layout as Mat4
            try self.addMesh(node.mesh, m.*);
        }
        for (span(node.children, node.children_count)) |child| try self.addNode(child);
    }

    fn addMesh(self: *Builder, mesh: *const c.cgltf_mesh, world: matrix.Mat4) BuildError!void {
        for (span(mesh.primitives, mesh.primitives_count)) |*prim| try self.addPrimitive(prim, world);
    }

    fn addPrimitive(self: *Builder, prim: *const c.cgltf_primitive, world: matrix.Mat4) BuildError!void {
        if (prim.type != c.cgltf_primitive_type_triangles) {
            std.debug.print("[-] glTF: skipping a non-triangle primitive (strips/fans/lines/points)\n", .{});
            return;
        }

        var positions: ?*c.cgltf_accessor = null;
        var normals: ?*c.cgltf_accessor = null;
        var uvs: ?*c.cgltf_accessor = null;
        for (span(prim.attributes, prim.attributes_count)) |*attr| {
            switch (attr.type) {
                c.cgltf_attribute_type_position => positions = accessorOfType(attr.data, c.cgltf_type_vec3),
                c.cgltf_attribute_type_normal => normals = accessorOfType(attr.data, c.cgltf_type_vec3),
                c.cgltf_attribute_type_texcoord => if (attr.index == 0) {
                    uvs = accessorOfType(attr.data, c.cgltf_type_vec2);
                },
                else => {},
            }
        }

        const pos = positions orelse return;
        const count: usize = pos.count;
        if (self.vertices.items.len + count > std.math.maxInt(u32)) return error.TooManyVertices;
        const base: u32 = @intCast(self.vertices.items.len);
        const nm = NormalMatrix.init(world);

        // Vertices, with the node transform baked in
        const new_verts = try self.vertices.addManyAsSlice(self.allocator, count);
        for (new_verts, 0..) |*v, i| {
            v.* = .{
                .pos = transformPoint(world, readVec(3, pos, i)),
                .normal = if (normals) |n| nm.apply(readVec(3, n, i)) else .{ 0, 0, 0 },
                .uv = if (uvs) |u| readVec(2, u, i) else .{ 0, 0 },
            };
        }

        // Indices, rebased onto this primitive's first vertex and range-checked
        const first = self.indices.items.len;
        if (prim.indices != null) {
            const idx = prim.indices;
            const out = try self.indices.addManyAsSlice(self.allocator, idx.*.count);
            for (out, 0..) |*o, i| {
                const raw = c.cgltf_accessor_read_index(idx, i);
                if (raw >= count) return error.InvalidGltf;
                o.* = base + @as(u32, @intCast(raw));
            }
        } else {
            const out = try self.indices.addManyAsSlice(self.allocator, count);
            for (out, 0..) |*o, i| o.* = base + @as(u32, @intCast(i));
        }

        const tris = self.indices.items[first..];
        if (tris.len % 3 != 0) return error.InvalidGltf;

        // A mirroring transform (negative determinant) reverses winding: restore it
        if (nm.mirrored) {
            var t: usize = 0;
            while (t < tris.len) : (t += 3) std.mem.swap(u32, &tris[t + 1], &tris[t + 2]);
        }

        if (normals == null) generateNormals(new_verts, tris, base);
    }
};

// ---- textures ----

/// The base colour image of the first material that has one (falling back to the
/// file's first image), decoded to RGBA8. A missing or unreadable image is a warning,
/// not an error: the model still loads and draws untextured.
fn loadBaseColor(allocator: std.mem.Allocator, data: *const c.cgltf_data, path: []const u8) !?Image {
    const image: *const c.cgltf_image = blk: {
        for (span(data.materials, data.materials_count)) |*material| {
            const tex = material.pbr_metallic_roughness.base_color_texture.texture;
            if (tex != null and tex.*.image != null) break :blk tex.*.image;
        }
        if (data.images_count > 0) break :blk &data.images[0..1][0];
        return null;
    };

    return decodeImage(allocator, image, path) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {
            std.debug.print("[-] glTF: base colour texture not loaded ({s})\n", .{@errorName(err)});
            return null;
        },
    };
}

fn decodeImage(allocator: std.mem.Allocator, image: *const c.cgltf_image, path: []const u8) !Image {
    var w: c_int = 0;
    var h: c_int = 0;
    var channels: c_int = 0;
    var pixels: [*c]u8 = null;

    if (image.buffer_view != null) {
        // Embedded in a buffer (typical for .glb)
        const view = image.buffer_view;
        const bytes = c.cgltf_buffer_view_data(view);
        if (bytes == null) return error.ImageDataMissing;
        pixels = c.stbi_load_from_memory(bytes, @intCast(view.*.size), &w, &h, &channels, 4);
    } else if (image.uri != null) {
        const uri = std.mem.span(image.uri);
        if (std.mem.startsWith(u8, uri, "data:")) return error.DataUriNotSupported;

        // URIs can be percent-encoded ("my%20file.png"): decode a copy, cgltf owns the original
        const decoded = try allocator.dupeSentinel(u8, uri, 0);
        defer allocator.free(decoded);
        const len = c.cgltf_decode_uri(decoded.ptr);

        // The URI is relative to the .gltf file's folder
        const dir = std.fs.path.dirname(path) orelse ".";
        const fullPath = try std.fs.path.joinZ(allocator, &.{ dir, decoded[0..len] });
        defer allocator.free(fullPath);
        pixels = c.stbi_load(fullPath.ptr, &w, &h, &channels, 4); // 4 = always RGBA
    } else {
        return error.ImageDataMissing;
    }

    if (pixels == null) {
        std.debug.print("[-] stb_image: {s}\n", .{c.stbi_failure_reason()});
        return error.ImageDecodeFailed;
    }
    defer c.stbi_image_free(pixels);

    // Copy out of stb's buffer so the scene frees every image the same way
    const size = @as(usize, @intCast(w)) * @as(usize, @intCast(h)) * 4;
    const owned = try allocator.dupe(u8, pixels[0..size]);
    std.debug.print("[*] Texture loaded: {d}x{d}\n", .{ w, h });
    return .{ .pixels = owned, .width = @intCast(w), .height = @intCast(h) };
}

// ---- helpers ----

/// Slice view of a C array. Safe for count == 0, where the C pointer is often null.
fn span(ptr: anytype, count: usize) []const @typeInfo(@TypeOf(ptr)).pointer.child {
    if (count == 0) return &.{};
    return ptr[0..count];
}

/// The accessor, but only if it has the component layout we expect (vec3 / vec2).
fn accessorOfType(acc: [*c]c.cgltf_accessor, expected: c.cgltf_type) ?*c.cgltf_accessor {
    if (acc != null and acc.*.type == expected) return acc;
    return null;
}

fn readVec(comptime n: usize, acc: *const c.cgltf_accessor, i: usize) [n]f32 {
    var out: [n]f32 = @splat(0);
    _ = c.cgltf_accessor_read_float(acc, i, &out, n); // handles normalized/quantized data too
    return out;
}

fn transformPoint(m: matrix.Mat4, p: [3]f32) [3]f32 {
    const r = matrix.mulVec4(m, .{ p[0], p[1], p[2], 1 });
    return .{ r[0], r[1], r[2] };
}

fn cross(a: [3]f32, b: [3]f32) [3]f32 {
    return .{
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    };
}

fn dot(a: [3]f32, b: [3]f32) f32 {
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}

fn normalize(v: [3]f32) [3]f32 {
    const len = @sqrt(dot(v, v));
    if (len < 1e-12) return .{ 0, 0, 1 };
    return .{ v[0] / len, v[1] / len, v[2] / len };
}

/// Transforms normals correctly under non-uniform scale, which needs the inverse-transpose
/// of the upper 3x3. That equals the cofactor matrix (columns are cross products of the
/// other two columns) divided by the determinant. Direction is all we need, so only the
/// determinant's sign matters.
const NormalMatrix = struct {
    cols: [3][3]f32,
    mirrored: bool,

    fn init(m: matrix.Mat4) NormalMatrix {
        const c0 = [3]f32{ m[0][0], m[0][1], m[0][2] };
        const c1 = [3]f32{ m[1][0], m[1][1], m[1][2] };
        const c2 = [3]f32{ m[2][0], m[2][1], m[2][2] };
        const x0 = cross(c1, c2);
        return .{
            .cols = .{ x0, cross(c2, c0), cross(c0, c1) },
            .mirrored = dot(c0, x0) < 0,
        };
    }

    fn apply(self: NormalMatrix, n: [3]f32) [3]f32 {
        var r: [3]f32 = undefined;
        for (0..3) |i| r[i] = self.cols[0][i] * n[0] + self.cols[1][i] * n[1] + self.cols[2][i] * n[2];
        if (self.mirrored) r = .{ -r[0], -r[1], -r[2] };
        return normalize(r);
    }
};

/// Smooth, area-weighted vertex normals for primitives that came without any.
/// `tris` holds indices into the full vertex list; `base` is `verts`' offset in it.
fn generateNormals(verts: []Vertex, tris: []const u32, base: u32) void {
    for (verts) |*v| v.normal = .{ 0, 0, 0 };

    var t: usize = 0;
    while (t < tris.len) : (t += 3) {
        const a = &verts[tris[t] - base];
        const b = &verts[tris[t + 1] - base];
        const d = &verts[tris[t + 2] - base];
        const e1 = [3]f32{ b.pos[0] - a.pos[0], b.pos[1] - a.pos[1], b.pos[2] - a.pos[2] };
        const e2 = [3]f32{ d.pos[0] - a.pos[0], d.pos[1] - a.pos[1], d.pos[2] - a.pos[2] };
        const face = cross(e1, e2); // length = 2 * triangle area, so bigger faces weigh more
        for ([_]*Vertex{ a, b, d }) |v| {
            for (0..3) |k| v.normal[k] += face[k];
        }
    }

    for (verts) |*v| v.normal = normalize(v.normal);
}

fn printSummary(path: [:0]const u8, mesh: Mesh) void {
    var lo: [3]f32 = @splat(std.math.floatMax(f32));
    var hi: [3]f32 = @splat(-std.math.floatMax(f32));
    for (mesh.vertices) |v| {
        for (0..3) |k| {
            lo[k] = @min(lo[k], v.pos[k]);
            hi[k] = @max(hi[k], v.pos[k]);
        }
    }
    std.debug.print(
        "[*] Loaded {s}: {d} vertices, {d} triangles, bounds ({d:.2}, {d:.2}, {d:.2}) to ({d:.2}, {d:.2}, {d:.2})\n",
        .{ path, mesh.vertices.len, mesh.indices.len / 3, lo[0], lo[1], lo[2], hi[0], hi[1], hi[2] },
    );
}
