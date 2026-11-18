// Layout must match the vertex input state in pipeline.zig:
//   location 0 = pos   (offset 0,  R32G32B32_SFLOAT)
//   location 1 = color (offset 12, R32G32B32_SFLOAT)   stride = 24
pub const Vertex = extern struct { pos: [3]f32, color: [3]f32 };

pub const cube_vertices = [_]Vertex{
    .{ .pos = .{ -1, -1, -1 }, .color = .{ 1, 0, 0 } }, // 0
    .{ .pos = .{ 1, -1, -1 }, .color = .{ 0, 1, 0 } }, // 1
    .{ .pos = .{ 1, 1, -1 }, .color = .{ 0, 0, 1 } }, // 2
    .{ .pos = .{ -1, 1, -1 }, .color = .{ 1, 1, 0 } }, // 3
    .{ .pos = .{ -1, -1, 1 }, .color = .{ 1, 0, 1 } }, // 4
    .{ .pos = .{ 1, -1, 1 }, .color = .{ 0, 1, 1 } }, // 5
    .{ .pos = .{ 1, 1, 1 }, .color = .{ 1, 1, 1 } }, // 6
    .{ .pos = .{ -1, 1, 1 }, .color = .{ 0.3, 0.3, 0.3 } }, // 7
};

// Counter-clockwise seen from outside (right-handed, Y up)
pub const cube_indices = [_]u16{
    4, 5, 6, 4, 6, 7, // +z
    1, 0, 3, 1, 3, 2, // -z
    1, 2, 6, 1, 6, 5, // +x
    4, 7, 3, 4, 3, 0, // -x
    3, 7, 6, 3, 6, 2, // +y
    0, 1, 5, 0, 5, 4, // -y
};
