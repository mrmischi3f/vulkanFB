const std = @import("std");
const types = @import("types.zig");
const scene_ = @import("../core/scene.zig");

pub const Serializer = struct {
    allocator: std.mem.Allocator,
    io: std.Io,

    pub fn init(alloc: std.mem.Allocator, io: std.Io) Serializer {
        return .{
            .allocator = alloc,
            .io = io,
        };
    }

    pub fn serializeScene(self: *Serializer, scene: *scene_.Scene, path: [:0]const u8) !void {
        _ = scene;
        var allocatedWriter: std.Io.Writer.Allocating = .init(self.allocator);
        defer allocatedWriter.deinit();
        try self.createHeader(&allocatedWriter.writer);
        try self.writeFile(&allocatedWriter, path);
    }

    fn createHeader(self: Serializer, w: *std.Io.Writer) !void {
        _ = self;
        const header: types.Header = .{
            .magicNum = 0x534E4443,
            .version = 0x01,
        };
        try w.writeStruct(header, .big);
    }

    fn writeFile(self: *Serializer, aw: *std.Io.Writer.Allocating, path: [:0]const u8) !void {
        var f: std.Io.File = undefined;
        const cwd = std.Io.Dir.cwd();

        if (cwd.access(self.io, path, .{})) |_| {
            f = try cwd.openFile(self.io, path, .{ .mode = .write_only });
        } else |err| switch (err) {
            error.FileNotFound => f = try cwd.createFile(self.io, path, .{}),
            else => return err, // permission denied etc. → pass it up
        }

        try f.writePositionalAll(self.io, aw.written(), 0);
    }
};
