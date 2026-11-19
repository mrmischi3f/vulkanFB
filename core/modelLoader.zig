const std = @import("std");
const c = @import("c");
const Mesh = @import("scene.zig").Mesh;
const Vertex = @import("vertex.zig").Vertex;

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

pub fn loadModel(allocator: std.mem.Allocator, path: [:0]const u8) !Mesh {
    const options = std.mem.zeroes(c.cgltf_options);
    var data: [*c]c.cgltf_data = null;

    try gltfCheck(c.cgltf_parse_file(&options, path.ptr, &data));
    defer c.cgltf_free(data);
    try gltfCheck(c.cgltf_load_buffers(&options, data, path.ptr));
    try gltfCheck(c.cgltf_validate(data));

    return meshFromGltf(allocator, data);
}

fn meshFromGltf(allocator: std.mem.Allocator, data: *c.cgltf_data) !Mesh {
    var vertices: std.ArrayList(Vertex) = .empty;
    errdefer vertices.deinit(allocator);
    var indices: std.ArrayList(u32) = .empty;
    errdefer indices.deinit(allocator);

    for (data.meshes[0..data.meshes_count]) |*mesh| {
        for (mesh.primitives[0..mesh.primitives_count]) |*prim| {
            if (prim.type != c.cgltf_primitive_type_triangles) continue;

            var positions: ?*c.cgltf_accessor = null;
            var normals: ?*c.cgltf_accessor = null;
            var uvs: ?*c.cgltf_accessor = null;

            for (prim.attributes[0..prim.attributes_count]) |*attr| {
                switch (attr.type) {
                    c.cgltf_attribute_type_position => positions = attr.data,
                    c.cgltf_attribute_type_normal => normals = attr.data,
                    c.cgltf_attribute_type_texcoord => if (attr.index == 0) {
                        uvs = attr.data;
                    },
                    else => {},
                }
            }

            const pos = positions orelse continue;
            const count: usize = pos.count;
            const base: u32 = @intCast(vertices.items.len);

            const new_verts = try vertices.addManyAsSlice(allocator, count);
            for (new_verts, 0..) |*v, i| {
                v.* = .{
                    .pos = readVec(3, pos, i),
                    .normal = if (normals) |n| readVec(3, n, i) else .{ 0, 0, 1 },
                    .uv = if (uvs) |u| readVec(2, u, i) else .{ 0, 0 },
                };
            }

            if (prim.indices != null) {
                const idx = prim.indices;
                const new_idx = try indices.addManyAsSlice(allocator, idx.*.count);
                for (new_idx, 0..) |*o, i| {
                    o.* = base + @as(u32, @intCast(c.cgltf_accessor_read_index(idx, i)));
                }
            } else {
                const new_idx = try indices.addManyAsSlice(allocator, count);
                for (new_idx, 0..) |*o, i| o.* = base + @as(u32, @intCast(i));
            }
        }
    }

    const owned_vertices = try vertices.toOwnedSlice(allocator);
    errdefer allocator.free(owned_vertices);
    return .{
        .vertices = owned_vertices,
        .indices = try indices.toOwnedSlice(allocator),
    };
}

fn readVec(comptime n: usize, acc: *c.cgltf_accessor, i: usize) [n]f32 {
    var out: [n]f32 = @splat(0);
    _ = c.cgltf_accessor_read_float(acc, i, &out, n);
    return out;
}
