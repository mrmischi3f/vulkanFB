const std = @import("std");
const internals = @import("internals.zig");

const JobFn = *const fn (data: ?*anyopaque) void;

pub const Thread = struct {
    handle: internals.HANDLE,
    id: internals.DWORD,

    pub fn wait(self: *Thread) void {
        _ = internals.WaitForSingleObject(self.handle, internals.INFINITE);
        _ = internals.CloseHandle(self.handle);
        std.debug.print("Thread finished???", .{});
    }
};

pub fn runInThread(comptime f: JobFn, params: ?*anyopaque) !Thread {
    const Wrapper = struct {
        fn entry(p: ?*anyopaque) callconv(.winapi) internals.DWORD {
            f(p);
            return 0;
        }
    };

    var thread_id: internals.DWORD = 0;
    const handle = internals.CreateThread(
        null,
        0,
        Wrapper.entry,
        params,
        0,
        &thread_id,
    ) orelse return error.ThreadCreationFailed;

    return .{ .handle = handle, .id = thread_id };
}
