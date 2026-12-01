// Layout must match the vertex input state in pipeline.zig:
//   location 0 = pos    (offset 0,  R32G32B32_SFLOAT)
//   location 1 = normal (offset 12, R32G32B32_SFLOAT)
//   location 2 = uv     (offset 24, R32G32_SFLOAT)      stride = 32
pub const Vertex = extern struct {
    pos: [3]f32,
    normal: [3]f32,
    uv: [2]f32,
};

const n = 0.57735027; // 1 / sqrt(3)

pub const cube_vertices = [_]Vertex{
    .{ .pos = .{ -1, -1, -1 }, .normal = .{ -n, -n, -n }, .uv = .{ 0, 1 } }, // 0
    .{ .pos = .{ 1, -1, -1 }, .normal = .{ n, -n, -n }, .uv = .{ 1, 1 } }, // 1
    .{ .pos = .{ 1, 1, -1 }, .normal = .{ n, n, -n }, .uv = .{ 1, 0 } }, // 2
    .{ .pos = .{ -1, 1, -1 }, .normal = .{ -n, n, -n }, .uv = .{ 0, 0 } }, // 3
    .{ .pos = .{ -1, -1, 1 }, .normal = .{ -n, -n, n }, .uv = .{ 0, 1 } }, // 4
    .{ .pos = .{ 1, -1, 1 }, .normal = .{ n, -n, n }, .uv = .{ 1, 1 } }, // 5
    .{ .pos = .{ 1, 1, 1 }, .normal = .{ n, n, n }, .uv = .{ 1, 0 } }, // 6
    .{ .pos = .{ -1, 1, 1 }, .normal = .{ -n, n, n }, .uv = .{ 0, 0 } }, // 7
};

// Counter-clockwise seen from outside (right-handed, Y up)
pub const cube_indices = [_]u32{
    4, 5, 6, 4, 6, 7, // +z
    1, 0, 3, 1, 3, 2, // -z
    1, 2, 6, 1, 6, 5, // +x
    4, 7, 3, 4, 3, 0, // -x
    3, 7, 6, 3, 6, 2, // +y
    0, 1, 5, 0, 5, 4, // -y
};
