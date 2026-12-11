const std = @import("std");
const c = @import("c");
const Image = @import("scene.zig").Image;

pub const Skybox = struct {
    allocator: std.mem.Allocator,
    images: std.ArrayList(Image) = .empty,

    pub fn create(alloc: std.mem.Allocator) Skybox {
        return .{
            .allocator = alloc,
        };
    }

    // The order Vulkan expects a cubemap's faces in: +X, -X, +Y, -Y, +Z, -Z
    const faces = [_][]const u8{ "right", "left", "top", "bottom", "front", "back" };

    /// Loads right.jpg, left.jpg, top.jpg, bottom.jpg, front.jpg and back.jpg from `path`.
    pub fn init(self: *Skybox, path: []const u8) !void {
        try self.images.ensureTotalCapacity(self.allocator, faces.len);
        for (faces) |face| {
            const imagePath = try self.allocator.print("{s}/{s}.jpg", .{ path, face });
            defer self.allocator.free(imagePath);
            self.images.appendAssumeCapacity(try self.readImage(imagePath));
        }
    }

    pub fn deinit(self: *Skybox) void {
        for (self.images.items) |image| {
            self.allocator.free(image.pixels);
        }
        self.images.clearAndFree(self.allocator);
    }

    fn readImage(self: *Skybox, path: []const u8) !Image {
        const terminatedPath = try self.allocator.dupeSentinel(u8, path, 0);
        defer self.allocator.free(terminatedPath);

        var width: c_int = 0;
        var height: c_int = 0;
        var fileChannels: c_int = 0;
        const imgData = c.stbi_load(terminatedPath.ptr, &width, &height, &fileChannels, 4); // 4 = always RGBA
        if (imgData == null) return error.ImageLoadFailed;
        defer c.stbi_image_free(imgData);

        const w: u32 = @intCast(width);
        const h: u32 = @intCast(height);
        const size = @as(usize, w) * h * 4;
        return .{
            .pixels = try self.allocator.dupe(u8, imgData[0..size]),
            .width = w,
            .height = h,
            .channels = 4,
        };
    }
};
