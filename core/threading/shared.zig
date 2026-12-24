//! Everything the threads exchange. Each piece is safe to use from several threads.
//! Declare one global instance, e.g. `var shared: Shared = .{};` in main.zig.
const std = @import("std");
const internals = @import("internals.zig");

pub const max_bodies = 4096;

pub const Shared = struct {
    /// Set to false to ask every thread to finish its loop.
    running: std.atomic.Value(bool) = .init(true),
    /// Window client size: width in the high 32 bits, height in the low 32.
    window_size: std.atomic.Value(u64) = .init(0),
    /// Any thread pushes, the physics thread drains.
    commands: Queue(Command, 1024) = .{},
    /// The physics thread writes, the render thread reads.
    snapshots: TripleBuffer(Snapshot) = .{ .bufs = .{ .{}, .{}, .{} } },
    allocator: ?std.mem.Allocator = null,

    pub fn setWindowSize(s: *Shared, width: u32, height: u32) void {
        s.window_size.store(@as(u64, width) << 32 | height, .release);
    }

    pub fn getWindowSize(s: *Shared) struct { width: u32, height: u32 } {
        const v = s.window_size.load(.acquire);
        return .{ .width = @truncate(v >> 32), .height = @truncate(v) };
    }

    pub fn setAllocator(s: *Shared, alloc: std.mem.Allocator) void {
        s.allocator = alloc;
    }
};

// ------------------------------------------------------------------ messages

/// Requests to the physics thread. Add cases as your game needs them.
pub const Command = union(enum) {
    /// Creates the body, or replaces the one that already has this id.
    spawn: struct {
        id: u32,
        kind: BodyKind,
        at: Transform,
        /// Collision box in the object's local space, with scale already applied.
        center: [3]f32,
        half: [3]f32,
    },
    despawn: u32,
    set_velocity: struct { id: u32, velocity: [3]f32 },
};

pub const BodyKind = enum { static, dynamic };

pub const Transform = struct {
    pos: [3]f32 = .{ 0, 0, 0 },
    rot: [4]f32 = .{ 0, 0, 0, 1 }, // quaternion xyzw
};

/// prev and curr stay together, so the renderer can never mismatch them.
pub const BodyState = struct { id: u32, prev: Transform, curr: Transform };

pub const Snapshot = struct {
    /// QueryPerformanceCounter ticks when the step finished.
    time: i64 = 0,
    count: usize = 0,
    bodies: [max_bodies]BodyState = undefined,

    pub fn slice(s: *const Snapshot) []const BodyState {
        return s.bodies[0..s.count];
    }

    /// Interpolation factor: 0 shows prev, 1 shows curr.
    /// `now` and `step_ticks` are in QueryPerformanceCounter ticks.
    pub fn alpha(s: *const Snapshot, now: i64, step_ticks: i64) f32 {
        const elapsed: f32 = @floatFromInt(now - s.time);
        return std.math.clamp(elapsed / @as(f32, @floatFromInt(step_ticks)), 0, 1);
    }
};

// -------------------------------------------------------------- the two tools

/// Any number of producers, exactly one consumer.
pub fn Queue(comptime T: type, comptime capacity: usize) type {
    return struct {
        const Self = @This();

        lock: internals.SRWLOCK = .{},
        lists: [2][capacity]T = undefined,
        len: usize = 0,
        active: u1 = 0,

        /// Any thread. Returns false if the queue is full.
        pub fn push(self: *Self, item: T) bool {
            internals.AcquireSRWLockExclusive(&self.lock);
            defer internals.ReleaseSRWLockExclusive(&self.lock);
            if (self.len == capacity) return false;
            self.lists[self.active][self.len] = item;
            self.len += 1;
            return true;
        }

        /// Consumer thread only. The slice is valid until its next drain().
        pub fn drain(self: *Self) []const T {
            internals.AcquireSRWLockExclusive(&self.lock);
            defer internals.ReleaseSRWLockExclusive(&self.lock);
            const items = self.lists[self.active][0..self.len];
            self.active ^= 1;
            self.len = 0;
            return items;
        }
    };
}

/// One writer thread, one reader thread, no locks. The reader always gets the
/// newest finished value and neither side ever waits.
pub fn TripleBuffer(comptime T: type) type {
    return struct {
        const Self = @This();
        const fresh: u8 = 4;

        bufs: [3]T,
        middle: std.atomic.Value(u8) = .init(1),
        w: u8 = 0, // only the writer touches this
        r: u8 = 2, // only the reader touches this

        /// Writer: fill this in completely, then call publish().
        pub fn writePtr(self: *Self) *T {
            return &self.bufs[self.w];
        }

        pub fn publish(self: *Self) void {
            self.w = self.middle.swap(self.w | fresh, .acq_rel) & 3;
        }

        /// Reader: the result stays valid until the next call to latest().
        pub fn latest(self: *Self) *const T {
            if (self.middle.load(.monotonic) & fresh != 0)
                self.r = self.middle.swap(self.r, .acq_rel) & 3;
            return &self.bufs[self.r];
        }
    };
}
