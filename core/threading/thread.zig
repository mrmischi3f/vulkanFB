const std = @import("std");
const internals = @import("internals.zig");

pub const JobFn = *const fn (data: ?*anyopaque) void;

pub const Options = struct {
    /// Shown in the debugger. Empty means no name.
    name: []const u8 = "",
    /// Stack size in bytes. 0 uses the default from the exe, usually 1 MB.
    stack_size: usize = 0,
};

pub const Thread = struct {
    handle: internals.HANDLE,
    id: internals.DWORD,

    /// Waits for the thread to finish, then frees its handle.
    /// Call exactly once per thread.
    pub fn join(self: Thread) void {
        const result = internals.WaitForSingleObject(self.handle, internals.INFINITE);
        std.debug.assert(result != internals.WAIT_FAILED); // bad or already-closed handle
        _ = internals.CloseHandle(self.handle);
        std.debug.print("[*] Thread {d} stopped\n", .{self.id});
    }
};

pub fn runInThread(comptime f: JobFn, params: ?*anyopaque, comptime options: Options) !Thread {
    const Wrapper = struct {
        fn entry(p: ?*anyopaque) callconv(.winapi) internals.DWORD {
            f(p);
            return 0;
        }
    };

    // With the flag, Windows reserves the full size but only commits pages as they are used.
    const flags: internals.DWORD = if (options.stack_size != 0)
        internals.STACK_SIZE_PARAM_IS_A_RESERVATION
    else
        0;

    var thread_id: internals.DWORD = 0;
    const handle = internals.CreateThread(
        null,
        options.stack_size,
        Wrapper.entry,
        params,
        flags,
        &thread_id,
    ) orelse return error.ThreadCreationFailed;

    if (options.name.len != 0) {
        // Only for debugging, so a failure here is ignored.
        _ = internals.SetThreadDescription(handle, std.unicode.utf8ToUtf16LeStringLiteral(options.name));
    }

    std.debug.print("[*] Thread {d} created ({s})\n", .{ thread_id, options.name });
    return .{ .handle = handle, .id = thread_id };
}
