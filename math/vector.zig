const std = @import("std");

/// 3D vector of f32. `extern` gives it a fixed C layout (3 packed floats, 12 bytes),
/// so it can be used directly in vertex data, push constants or buffers, and
/// converts to/from [3]f32 for free.
pub const Vec3 = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,

    pub const zero: Vec3 = .{ .x = 0, .y = 0, .z = 0 };
    pub const one: Vec3 = .{ .x = 1, .y = 1, .z = 1 };
    pub const unitX: Vec3 = .{ .x = 1, .y = 0, .z = 0 };
    pub const unitY: Vec3 = .{ .x = 0, .y = 1, .z = 0 };
    pub const unitZ: Vec3 = .{ .x = 0, .y = 0, .z = 1 };

    pub fn init(x: f32, y: f32, z: f32) Vec3 {
        return .{ .x = x, .y = y, .z = z };
    }

    /// All three components set to `v`, e.g. uniform scale.
    pub fn splat(v: f32) Vec3 {
        return .{ .x = v, .y = v, .z = v };
    }

    pub fn fromArray(a: [3]f32) Vec3 {
        return .{ .x = a[0], .y = a[1], .z = a[2] };
    }

    pub fn toArray(self: Vec3) [3]f32 {
        return .{ self.x, self.y, self.z };
    }

    // ---- arithmetic ----

    pub fn add(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = a.x + b.x, .y = a.y + b.y, .z = a.z + b.z };
    }

    pub fn sub(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = a.x - b.x, .y = a.y - b.y, .z = a.z - b.z };
    }

    pub fn neg(a: Vec3) Vec3 {
        return .{ .x = -a.x, .y = -a.y, .z = -a.z };
    }

    /// Multiply by a scalar.
    pub fn scale(a: Vec3, s: f32) Vec3 {
        return .{ .x = a.x * s, .y = a.y * s, .z = a.z * s };
    }

    /// Component-wise product (e.g. applying a per-axis scale).
    pub fn mul(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = a.x * b.x, .y = a.y * b.y, .z = a.z * b.z };
    }

    /// a + b * s, handy for moving along a direction: pos.addScaled(cam.forward(), speed * dt)
    pub fn addScaled(a: Vec3, b: Vec3, s: f32) Vec3 {
        return .{ .x = a.x + b.x * s, .y = a.y + b.y * s, .z = a.z + b.z * s };
    }

    // ---- geometry ----

    pub fn dot(a: Vec3, b: Vec3) f32 {
        return a.x * b.x + a.y * b.y + a.z * b.z;
    }

    /// Right-handed cross product: unitX.cross(unitY) == unitZ.
    pub fn cross(a: Vec3, b: Vec3) Vec3 {
        return .{
            .x = a.y * b.z - a.z * b.y,
            .y = a.z * b.x - a.x * b.z,
            .z = a.x * b.y - a.y * b.x,
        };
    }

    pub fn lengthSq(a: Vec3) f32 {
        return a.dot(a);
    }

    pub fn length(a: Vec3) f32 {
        return @sqrt(a.lengthSq());
    }

    pub fn distance(a: Vec3, b: Vec3) f32 {
        return a.sub(b).length();
    }

    /// Unit-length copy. Returns zero for a (near) zero vector instead of NaNs.
    pub fn normalize(a: Vec3) Vec3 {
        const len = a.length();
        if (len < 1e-8) return zero;
        return a.scale(1.0 / len);
    }

    pub fn lerp(a: Vec3, b: Vec3, t: f32) Vec3 {
        return a.add(b.sub(a).scale(t));
    }

    /// Reflect `a` about a unit-length `normal`.
    pub fn reflect(a: Vec3, normal: Vec3) Vec3 {
        return a.sub(normal.scale(2.0 * a.dot(normal)));
    }

    pub fn min(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = @min(a.x, b.x), .y = @min(a.y, b.y), .z = @min(a.z, b.z) };
    }

    pub fn max(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = @max(a.x, b.x), .y = @max(a.y, b.y), .z = @max(a.z, b.z) };
    }

    // ---- comparison ----

    pub fn eql(a: Vec3, b: Vec3) bool {
        return a.x == b.x and a.y == b.y and a.z == b.z;
    }

    pub fn approxEq(a: Vec3, b: Vec3, tolerance: f32) bool {
        return std.math.approxEqAbs(f32, a.x, b.x, tolerance) and
            std.math.approxEqAbs(f32, a.y, b.y, tolerance) and
            std.math.approxEqAbs(f32, a.z, b.z, tolerance);
    }
};

pub const Vec4 = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,
    w: f32 = 0,

    pub const zero: Vec4 = .{ .x = 0, .y = 0, .z = 0, .w = 0 };
    pub const one: Vec4 = .{ .x = 1, .y = 1, .z = 1, .w = 1 };
    pub const unitX: Vec4 = .{ .x = 1, .y = 0, .z = 0, .w = 0 };
    pub const unitY: Vec4 = .{ .x = 0, .y = 1, .z = 0, .w = 0 };
    pub const unitZ: Vec4 = .{ .x = 0, .y = 0, .z = 1, .w = 0 };
    pub const unitW: Vec4 = .{ .x = 0, .y = 0, .z = 0, .w = 1 };

    pub fn init(x: f32, y: f32, z: f32, w: f32) Vec4 {
        return .{ .x = x, .y = y, .z = z, .w = w };
    }

    /// All four components set to `v`.
    pub fn splat(v: f32) Vec4 {
        return .{ .x = v, .y = v, .z = v, .w = v };
    }

    /// Extends a Vec3: w = 1 for a point, w = 0 for a direction, or alpha for a color.
    pub fn fromVec3(v: Vec3, w: f32) Vec4 {
        return .{ .x = v.x, .y = v.y, .z = v.z, .w = w };
    }

    /// Drops w.
    pub fn xyz(self: Vec4) Vec3 {
        return .{ .x = self.x, .y = self.y, .z = self.z };
    }

    pub fn fromArray(a: [4]f32) Vec4 {
        return .{ .x = a[0], .y = a[1], .z = a[2], .w = a[3] };
    }

    pub fn toArray(self: Vec4) [4]f32 {
        return .{ self.x, self.y, self.z, self.w };
    }

    // ---- arithmetic ----

    pub fn add(a: Vec4, b: Vec4) Vec4 {
        return .{ .x = a.x + b.x, .y = a.y + b.y, .z = a.z + b.z, .w = a.w + b.w };
    }

    pub fn sub(a: Vec4, b: Vec4) Vec4 {
        return .{ .x = a.x - b.x, .y = a.y - b.y, .z = a.z - b.z, .w = a.w - b.w };
    }

    pub fn neg(a: Vec4) Vec4 {
        return .{ .x = -a.x, .y = -a.y, .z = -a.z, .w = -a.w };
    }

    /// Multiply by a scalar.
    pub fn scale(a: Vec4, s: f32) Vec4 {
        return .{ .x = a.x * s, .y = a.y * s, .z = a.z * s, .w = a.w * s };
    }

    /// Component-wise product (e.g. tinting one color by another).
    pub fn mul(a: Vec4, b: Vec4) Vec4 {
        return .{ .x = a.x * b.x, .y = a.y * b.y, .z = a.z * b.z, .w = a.w * b.w };
    }

    /// a + b * s
    pub fn addScaled(a: Vec4, b: Vec4, s: f32) Vec4 {
        return .{ .x = a.x + b.x * s, .y = a.y + b.y * s, .z = a.z + b.z * s, .w = a.w + b.w * s };
    }

    // ---- geometry ----

    pub fn dot(a: Vec4, b: Vec4) f32 {
        return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
    }

    pub fn lengthSq(a: Vec4) f32 {
        return a.dot(a);
    }

    pub fn length(a: Vec4) f32 {
        return @sqrt(a.lengthSq());
    }

    pub fn distance(a: Vec4, b: Vec4) f32 {
        return a.sub(b).length();
    }

    /// Unit-length copy. Returns zero for a (near) zero vector instead of NaNs.
    pub fn normalize(a: Vec4) Vec4 {
        const len = a.length();
        if (len < 1e-8) return zero;
        return a.scale(1.0 / len);
    }

    pub fn lerp(a: Vec4, b: Vec4, t: f32) Vec4 {
        return a.add(b.sub(a).scale(t));
    }

    // ---- comparison ----

    pub fn eql(a: Vec4, b: Vec4) bool {
        return a.x == b.x and a.y == b.y and a.z == b.z and a.w == b.w;
    }

    pub fn approxEq(a: Vec4, b: Vec4, tolerance: f32) bool {
        return std.math.approxEqAbs(f32, a.x, b.x, tolerance) and
            std.math.approxEqAbs(f32, a.y, b.y, tolerance) and
            std.math.approxEqAbs(f32, a.z, b.z, tolerance) and
            std.math.approxEqAbs(f32, a.w, b.w, tolerance);
    }
};

test "layout matches [3]f32" {
    try std.testing.expectEqual(@sizeOf([3]f32), @sizeOf(Vec3));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(Vec3, "x"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(Vec3, "y"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(Vec3, "z"));
}

test "arithmetic" {
    const a = Vec3.init(1, 2, 3);
    const b = Vec3.init(4, 5, 6);
    try std.testing.expect(a.add(b).eql(Vec3.init(5, 7, 9)));
    try std.testing.expect(b.sub(a).eql(Vec3.splat(3)));
    try std.testing.expect(a.scale(2).eql(Vec3.init(2, 4, 6)));
    try std.testing.expect(a.mul(b).eql(Vec3.init(4, 10, 18)));
    try std.testing.expect(a.neg().eql(Vec3.init(-1, -2, -3)));
    try std.testing.expect(a.addScaled(b, 2).eql(Vec3.init(9, 12, 15)));
}

test "dot, cross, length" {
    try std.testing.expectEqual(@as(f32, 32), Vec3.init(1, 2, 3).dot(Vec3.init(4, 5, 6)));
    try std.testing.expect(Vec3.unitX.cross(Vec3.unitY).eql(Vec3.unitZ));
    try std.testing.expect(Vec3.unitY.cross(Vec3.unitZ).eql(Vec3.unitX));
    try std.testing.expect(Vec3.unitZ.cross(Vec3.unitX).eql(Vec3.unitY));
    try std.testing.expectEqual(@as(f32, 5), Vec3.init(3, 4, 0).length());
    try std.testing.expectEqual(@as(f32, 5), Vec3.init(0, 0, 0).distance(Vec3.init(3, 4, 0)));
}

test "normalize" {
    try std.testing.expect(Vec3.init(0, 0, 10).normalize().approxEq(Vec3.unitZ, 1e-6));
    try std.testing.expect(Vec3.zero.normalize().eql(Vec3.zero)); // no NaNs
}

test "lerp and reflect" {
    try std.testing.expect(Vec3.zero.lerp(Vec3.splat(10), 0.5).eql(Vec3.splat(5)));
    // A vector heading down bounces off a floor whose normal is +Y.
    try std.testing.expect(Vec3.init(1, -1, 0).reflect(Vec3.unitY).approxEq(Vec3.init(1, 1, 0), 1e-6));
}

test "array round trip" {
    const v = Vec3.fromArray(.{ 1, 2, 3 });
    try std.testing.expectEqualSlices(f32, &.{ 1, 2, 3 }, &v.toArray());
}
