const std = @import("std");
const Vec3 = @import("../math/vector.zig").Vec3;
const Mat4 = @import("../math/matrix.zig").Mat4;

pub const Ray = struct {
    origin: Vec3,
    dir: Vec3,
};

pub const Aabb = struct {
    min: Vec3,
    max: Vec3,

    /// Contains nothing: expanding it by the first point gives a box around that point.
    pub const empty: Aabb = .{
        .min = Vec3.splat(std.math.inf(f32)),
        .max = Vec3.splat(-std.math.inf(f32)),
    };

    pub fn fromPoints(points: []const Vec3) Aabb {
        var box = empty;
        for (points) |p| box = box.expand(p);
        return box;
    }

    pub fn expand(self: Aabb, p: Vec3) Aabb {
        return .{ .min = self.min.min(p), .max = self.max.max(p) };
    }

    pub fn merge(a: Aabb, b: Aabb) Aabb {
        return .{ .min = a.min.min(b.min), .max = a.max.max(b.max) };
    }

    pub fn isEmpty(self: Aabb) bool {
        return self.min.x > self.max.x or self.min.y > self.max.y or self.min.z > self.max.z;
    }

    pub fn center(self: Aabb) Vec3 {
        return self.min.add(self.max).scale(0.5);
    }

    /// Half the size along each axis.
    pub fn extents(self: Aabb) Vec3 {
        return self.max.sub(self.min).scale(0.5);
    }

    pub fn contains(self: Aabb, p: Vec3) bool {
        return p.x >= self.min.x and p.x <= self.max.x and
            p.y >= self.min.y and p.y <= self.max.y and
            p.z >= self.min.z and p.z <= self.max.z;
    }

    pub fn overlaps(a: Aabb, b: Aabb) bool {
        return a.min.x <= b.max.x and a.max.x >= b.min.x and
            a.min.y <= b.max.y and a.max.y >= b.min.y and
            a.min.z <= b.max.z and a.max.z >= b.min.z;
    }

    /// The world-space box around this (local-space) box after transforming it by `m`.
    /// Works for any rotation and scale: the result stays axis-aligned, so it can be
    /// larger than a tight fit. Assumes column-major m[col][row], translation in m[3].
    pub fn transform(self: Aabb, m: Mat4) Aabb {
        const c = self.center().toArray();
        const e = self.extents().toArray();
        var newCenter: [3]f32 = undefined;
        var newExtents: [3]f32 = undefined;
        for (0..3) |row| {
            newCenter[row] = m[3][row];
            newExtents[row] = 0;
            for (0..3) |col| {
                newCenter[row] += m[col][row] * c[col];
                newExtents[row] += @abs(m[col][row]) * e[col];
            }
        }
        const nc = Vec3.fromArray(newCenter);
        const ne = Vec3.fromArray(newExtents);
        return .{ .min = nc.sub(ne), .max = nc.add(ne) };
    }

    /// Distance along the ray to where it enters the box, or null if it misses.
    /// Returns 0 if the origin is inside. `dir` doesn't need to be unit length,
    /// but the distance is then in units of `dir`.
    pub fn intersectRay(self: Aabb, ray: Ray) ?f32 {
        const o = ray.origin.toArray();
        const d = ray.dir.toArray();
        const lo = self.min.toArray();
        const hi = self.max.toArray();
        var tNear: f32 = 0; // ignore hits behind the origin
        var tFar = std.math.inf(f32);
        for (0..3) |i| {
            // dir 0 on an axis gives ±inf here, which the slab test handles
            const inv = 1.0 / d[i];
            var t0 = (lo[i] - o[i]) * inv;
            var t1 = (hi[i] - o[i]) * inv;
            if (t0 > t1) std.mem.swap(f32, &t0, &t1);
            tNear = @max(tNear, t0);
            tFar = @min(tFar, t1);
            if (tNear > tFar) return null;
        }
        return tNear;
    }
};
