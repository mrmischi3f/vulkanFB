const std = @import("std");
const c = @import("c");
const shared = @import("../threading/shared.zig");
const Transform = shared.Transform;

/// The Box3D world. Only the physics thread may touch it.
pub const PWorld = struct {
    allocator: std.mem.Allocator,
    worldId: c.b3WorldId,
    bodies: std.ArrayList(Body) = .empty,

    const Body = struct {
        id: u32, // index of the object in scene.objects
        handle: c.b3BodyId,
        kind: shared.BodyKind,
        prev: Transform,
        curr: Transform,
    };

    pub fn create(alloc: std.mem.Allocator) PWorld {
        const def = c.b3DefaultWorldDef(); // gravity is already (0, -10, 0)
        return .{ .allocator = alloc, .worldId = c.b3CreateWorld(&def) };
    }

    pub fn destroy(self: *PWorld) void {
        c.b3DestroyWorld(self.worldId); // also destroys every body and shape
        self.bodies.deinit(self.allocator);
    }

    pub fn spawn(self: *PWorld, cmd: @FieldType(shared.Command, "spawn")) !void {
        self.despawn(cmd.id); // replace the old body, if there is one
        if (self.bodies.items.len == shared.max_bodies) return error.TooManyBodies;
        try self.bodies.ensureUnusedCapacity(self.allocator, 1);

        // Always start from the default def: Box3D rejects a hand-built one
        var bodyDef = c.b3DefaultBodyDef();
        bodyDef.type = switch (cmd.kind) {
            .static => c.b3_staticBody,
            .dynamic => c.b3_dynamicBody,
        };
        const p = cmd.at.pos;
        const q = cmd.at.rot;
        bodyDef.position = .{ .x = p[0], .y = p[1], .z = p[2] };
        bodyDef.rotation = .{ .v = .{ .x = q[0], .y = q[1], .z = q[2] }, .s = q[3] };
        const handle = c.b3CreateBody(self.worldId, &bodyDef);

        // A body has no size or mass until it gets a shape
        const shapeDef = c.b3DefaultShapeDef();
        const h = cmd.half;
        const box = c.b3MakeOffsetBoxHull(
            @max(h[0], 0.01),
            @max(h[1], 0.01),
            @max(h[2], 0.01),
            .{ .x = cmd.center[0], .y = cmd.center[1], .z = cmd.center[2] },
        );
        _ = c.b3CreateHullShape(handle, &shapeDef, &box.base);

        self.bodies.appendAssumeCapacity(.{
            .id = cmd.id,
            .handle = handle,
            .kind = cmd.kind,
            .prev = cmd.at,
            .curr = cmd.at,
        });
    }

    pub fn despawn(self: *PWorld, id: u32) void {
        for (self.bodies.items, 0..) |body, i| {
            if (body.id != id) continue;
            c.b3DestroyBody(body.handle);
            _ = self.bodies.swapRemove(i);
            return;
        }
    }

    pub fn setVelocity(self: *PWorld, id: u32, v: [3]f32) void {
        for (self.bodies.items) |body| {
            if (body.id != id) continue;
            c.b3Body_SetAwake(body.handle, true);
            c.b3Body_SetLinearVelocity(body.handle, .{ .x = v[0], .y = v[1], .z = v[2] });
            return;
        }
    }

    pub fn step(self: *PWorld, dt: f32) void {
        c.b3World_Step(self.worldId, dt, 4); // 4 sub-steps
        for (self.bodies.items) |*body| {
            const p = c.b3Body_GetPosition(body.handle);
            const q = c.b3Body_GetRotation(body.handle);
            body.prev = body.curr;
            body.curr = .{ .pos = .{ p.x, p.y, p.z }, .rot = .{ q.v.x, q.v.y, q.v.z, q.s } };
        }
    }

    /// Static bodies are left out: they never move on their own.
    pub fn writeSnapshot(self: *const PWorld, out: *shared.Snapshot, time: i64) void {
        out.time = time;
        out.count = 0;
        for (self.bodies.items) |body| {
            if (body.kind == .static) continue;
            out.bodies[out.count] = .{ .id = body.id, .prev = body.prev, .curr = body.curr };
            out.count += 1;
        }
    }
};
