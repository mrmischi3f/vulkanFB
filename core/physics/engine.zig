const std = @import("std");
const c = @import("c.h");
const PWorld = @import("world.zig").PWorld;

const PEngine = struct {
    world: PWorld,

    fn init() PEngine {
        return .{
            .world = PWorld.create(),
        };
    }

    fn destroy(self: *PEngine) void {
        self.world.destroy();
    }
};

pub fn runPhysics(data: ?*anyopaque) void {
    _ = data;
    var pEngine = PEngine.init();
    defer pEngine.destroy();
}
