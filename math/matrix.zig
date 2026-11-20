//! 4x4 matrix math for a Vulkan renderer.
//!
//! Conventions (everything in this file follows them):
//!   - Column-major storage: m[col][row]. This matches GLSL's mat4, so a Mat4 can be
//!     pushed to the shader as is.
//!   - Column vectors: v' = M * v. mul(a, b) is a * b, so b is applied first.
//!   - Right-handed world and view space, Y up, camera looks down -Z.
//!   - Clip space is Vulkan's: Y down, depth 0 (near) .. 1 (far).
const std = @import("std");
const Vec3 = @import("vector.zig").Vec3;

pub const Mat4 = [4][4]f32;

/// r = a * b
pub fn mul(a: Mat4, b: Mat4) Mat4 {
    var r: Mat4 = std.mem.zeroes(Mat4);
    for (0..4) |col| for (0..4) |row| {
        for (0..4) |k| r[col][row] += a[k][row] * b[col][k];
    };
    return r;
}

pub fn identity() Mat4 {
    var m = std.mem.zeroes(Mat4);
    for (0..4) |i| m[i][i] = 1;
    return m;
}

pub fn transpose(m: Mat4) Mat4 {
    var r: Mat4 = undefined;
    for (0..4) |i| {
        for (0..4) |j| r[i][j] = m[j][i];
    }
    return r;
}

// ---- transforms ----

pub fn translate(x: f32, y: f32, z: f32) Mat4 {
    var m = identity();
    m[3][0] = x;
    m[3][1] = y;
    m[3][2] = z;
    return m;
}

pub fn scale(x: f32, y: f32, z: f32) Mat4 {
    var m = identity();
    m[0][0] = x;
    m[1][1] = y;
    m[2][2] = z;
    return m;
}

/// Rotation about X by `a` radians (right-handed: +Y turns toward +Z).
pub fn rotX(a: f32) Mat4 {
    var m = identity();
    m[1][1] = @cos(a);
    m[1][2] = @sin(a);
    m[2][1] = -@sin(a);
    m[2][2] = @cos(a);
    return m;
}

/// Rotation about Y by `a` radians (right-handed: +Z turns toward +X, +X toward -Z).
pub fn rotY(a: f32) Mat4 {
    var m = identity();
    m[0][0] = @cos(a);
    m[0][2] = -@sin(a);
    m[2][0] = @sin(a);
    m[2][2] = @cos(a);
    return m;
}

/// Rotation about Z by `a` radians (right-handed: +X turns toward +Y).
pub fn rotZ(a: f32) Mat4 {
    var m = identity();
    m[0][0] = @cos(a);
    m[0][1] = @sin(a);
    m[1][0] = -@sin(a);
    m[1][1] = @cos(a);
    return m;
}

// ---- cameras ----

/// View matrix for a camera at `eye` looking at `target`. `up` is usually Vec3.unitY.
/// Handy for orbit cameras and look-at targets; fails (NaNs) if forward is parallel to up.
pub fn lookAt(eye: Vec3, target: Vec3, up: Vec3) Mat4 {
    const f = target.sub(eye).normalize(); // forward
    const s = f.cross(up).normalize(); // right
    const u = s.cross(f); // true up

    var m = identity();
    m[0][0] = s.x;
    m[1][0] = s.y;
    m[2][0] = s.z;
    m[0][1] = u.x;
    m[1][1] = u.y;
    m[2][1] = u.z;
    m[0][2] = -f.x;
    m[1][2] = -f.y;
    m[2][2] = -f.z;
    m[3][0] = -s.dot(eye);
    m[3][1] = -u.dot(eye);
    m[3][2] = f.dot(eye);
    return m;
}

/// Perspective projection. `fovy` in radians. Maps view-space z in [-near, -far] to depth [0, 1].
pub fn perspective(fovy: f32, aspect: f32, near: f32, far: f32) Mat4 {
    std.debug.assert(aspect > 0 and near > 0 and far > near);
    const f = 1.0 / @tan(fovy / 2.0);
    var m = std.mem.zeroes(Mat4);
    m[0][0] = f / aspect;
    m[1][1] = -f; // Vulkan clip space has Y down
    m[2][2] = far / (near - far);
    m[2][3] = -1;
    m[3][2] = (near * far) / (near - far);
    return m;
}

/// Orthographic projection (UI, shadow maps). Same Vulkan conventions as perspective():
/// +Y in view space ends up at the top of the screen, depth is [0, 1].
pub fn ortho(left: f32, right: f32, bottom: f32, top: f32, near: f32, far: f32) Mat4 {
    var m = identity();
    m[0][0] = 2.0 / (right - left);
    m[1][1] = -2.0 / (top - bottom); // Y flip
    m[2][2] = 1.0 / (near - far);
    m[3][0] = -(right + left) / (right - left);
    m[3][1] = (top + bottom) / (top - bottom);
    m[3][2] = near / (near - far);
    return m;
}

// ---- applying a matrix ----

pub fn mulVec4(m: Mat4, v: [4]f32) [4]f32 {
    var r = [4]f32{ 0, 0, 0, 0 };
    for (0..4) |row| {
        for (0..4) |col| r[row] += m[col][row] * v[col];
    }
    return r;
}

/// Transforms a point (w = 1, so translation applies). Assumes an affine matrix:
/// no perspective divide is done.
pub fn transformPoint(m: Mat4, p: Vec3) Vec3 {
    const r = mulVec4(m, .{ p.x, p.y, p.z, 1 });
    return .{ .x = r[0], .y = r[1], .z = r[2] };
}

/// Transforms a direction (w = 0, so translation is ignored).
pub fn transformDir(m: Mat4, d: Vec3) Vec3 {
    const r = mulVec4(m, .{ d.x, d.y, d.z, 0 });
    return .{ .x = r[0], .y = r[1], .z = r[2] };
}

// ---- tests ----

fn expectVec3(expected: Vec3, actual: Vec3) !void {
    try std.testing.expectApproxEqAbs(expected.x, actual.x, 1e-5);
    try std.testing.expectApproxEqAbs(expected.y, actual.y, 1e-5);
    try std.testing.expectApproxEqAbs(expected.z, actual.z, 1e-5);
}

test "identity and translate" {
    const t = translate(1, 2, 3);
    try std.testing.expectEqual(t, mul(identity(), t));
    try std.testing.expectEqual(t, mul(t, identity()));
    try expectVec3(Vec3.init(1, 2, 3), transformPoint(t, Vec3.zero));
    try expectVec3(Vec3.init(1, 1, 1), transformDir(t, Vec3.one)); // directions ignore translation
}

test "mul order: right operand is applied first" {
    const m = mul(translate(5, 0, 0), scale(2, 2, 2));
    try expectVec3(Vec3.init(7, 0, 0), transformPoint(m, Vec3.unitX)); // scale, then move
}

test "rotations are right-handed" {
    const quarter = std.math.pi / 2.0;
    try expectVec3(Vec3.unitY, transformPoint(rotZ(quarter), Vec3.unitX));
    try expectVec3(Vec3.unitZ, transformPoint(rotX(quarter), Vec3.unitY));
    try expectVec3(Vec3.init(0, 0, -1), transformPoint(rotY(quarter), Vec3.unitX));
}

test "transpose" {
    const m = mul(translate(1, 2, 3), rotY(0.7));
    try std.testing.expectEqual(m, transpose(transpose(m)));
    try std.testing.expectEqual(m[3][0], transpose(m)[0][3]);
}

test "lookAt matches the camera's default view" {
    // Camera at (0,0,5) looking down -Z is the same as translate(0,0,-5).
    const v = lookAt(Vec3.init(0, 0, 5), Vec3.zero, Vec3.unitY);
    try expectVec3(Vec3.init(0, 0, -5), transformPoint(v, Vec3.zero));
    try expectVec3(Vec3.init(1, 0, -5), transformPoint(v, Vec3.unitX)); // +X stays on the right
}

test "perspective depth range is Vulkan's 0..1 and Y is flipped" {
    const p = perspective(std.math.degreesToRadians(60.0), 1.0, 0.1, 100.0);

    const nearClip = mulVec4(p, .{ 0, 0, -0.1, 1 });
    try std.testing.expectApproxEqAbs(@as(f32, 0), nearClip[2] / nearClip[3], 1e-5);
    const farClip = mulVec4(p, .{ 0, 0, -100, 1 });
    try std.testing.expectApproxEqAbs(@as(f32, 1), farClip[2] / farClip[3], 1e-5);

    const above = mulVec4(p, .{ 0, 1, -5, 1 }); // a point above the view axis
    try std.testing.expect(above[1] / above[3] < 0); // ends up at the top (negative NDC y)
}

test "ortho depth range and Y flip" {
    const o = ortho(-1, 1, -1, 1, 0.1, 100);
    try std.testing.expectApproxEqAbs(@as(f32, 0), mulVec4(o, .{ 0, 0, -0.1, 1 })[2], 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1), mulVec4(o, .{ 0, 0, -100, 1 })[2], 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -1), mulVec4(o, .{ 0, 1, -1, 1 })[1], 1e-5);
}
