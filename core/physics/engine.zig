const std = @import("std");
const internals = @import("../threading/internals.zig");
const Shared = @import("../threading/shared.zig").Shared;
const PWorld = @import("world.zig").PWorld;

const steps_per_second = 60;

/// Length of one physics step, in internals.ticks() units.
pub fn stepTicks() i64 {
    return @divTrunc(internals.ticksPerSecond(), steps_per_second);
}

/// Entry point of the physics thread.
pub fn runPhysics(data: ?*anyopaque) void {
    const shared: *Shared = @ptrCast(@alignCast(data));
    var world = PWorld.create(shared.allocator.?);
    defer world.destroy();

    // Without this, Sleep(1) can take about 15 ms
    _ = internals.timeBeginPeriod(1);
    defer _ = internals.timeEndPeriod(1);

    const step = stepTicks();
    var next = internals.ticks(); // when the next step is due

    while (shared.running.load(.acquire)) {
        for (shared.commands.drain()) |command| switch (command) {
            .spawn => |s| world.spawn(s) catch |err|
                std.debug.print("[-] Could not spawn body {d}: {s}\n", .{ s.id, @errorName(err) }),
            .despawn => |id| world.despawn(id),
            .set_velocity => |v| world.setVelocity(v.id, v.velocity),
        };

        const now = internals.ticks();
        if (now < next) {
            internals.Sleep(1);
            continue;
        }
        // After a long stall (breakpoint, laptop sleep) skip the lost time
        if (now - next > step * 8) next = now;

        world.step(1.0 / @as(f32, steps_per_second));
        world.writeSnapshot(shared.snapshots.writePtr(), next);
        shared.snapshots.publish();
        next += step;
    }
}
