const std = @import("std");

pub const Mat4 = [4][4]f32;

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

pub fn perspective(fovy: f32, aspect: f32, near: f32, far: f32) Mat4 {
    const f = 1.0 / @tan(fovy / 2.0);
    var m = std.mem.zeroes(Mat4);
    m[0][0] = f / aspect;
    m[1][1] = -f; // Vulkan clip space has Y down
    m[2][2] = far / (near - far);
    m[2][3] = -1;
    m[3][2] = (near * far) / (near - far);
    return m;
}

pub fn translate(x: f32, y: f32, z: f32) Mat4 {
    var m = identity();
    m[3][0] = x;
    m[3][1] = y;
    m[3][2] = z;
    return m;
}

pub fn rotY(a: f32) Mat4 {
    var m = identity();
    m[0][0] = @cos(a);
    m[0][2] = -@sin(a);
    m[2][0] = @sin(a);
    m[2][2] = @cos(a);
    return m;
}

pub fn rotX(a: f32) Mat4 {
    var m = identity();
    m[1][1] = @cos(a);
    m[1][2] = @sin(a);
    m[2][1] = -@sin(a);
    m[2][2] = @cos(a);
    return m;
}

pub fn rotZ(a: f32) Mat4 {
    var m = identity();
    m[0][0] = @cos(a);
    m[0][1] = @sin(a);
    m[1][0] = -@sin(a);
    m[1][1] = @cos(a);
    return m;
}

pub fn scale(x: f32, y: f32, z: f32) Mat4 {
    var m = identity();
    m[0][0] = x;
    m[1][1] = y;
    m[2][2] = z;
    return m;
}
