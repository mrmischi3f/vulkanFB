const std = @import("std");
const c = @import("c");

pub const PWorld = struct {
    worldId: c.b3WorldId,

    pub fn create() PWorld {
        const def = c.b3DefaultWorldDef();
        const id = c.b3CreateWorld(&def);

        return .{
            .worldId = id,
        };
    }

    pub fn destroy(self: *PWorld) void {
        c.b3DestroyWorld(self.worldId);
    }
};
