const std = @import("std");

pub const HANDLE = ?*anyopaque;
pub const SIZE_T = usize;
pub const DWORD = u32;
pub const LPDWORD = ?*DWORD;
pub const BOOL = bool;
pub const INFINITE = 0xFFFFFFFF;

pub const WAIT_FAILED: DWORD = 0xFFFFFFFF;
pub const STACK_SIZE_PARAM_IS_A_RESERVATION: DWORD = 0x00010000;

pub const SRWLOCK = extern struct { ptr: ?*anyopaque = null };
pub extern "kernel32" fn AcquireSRWLockExclusive(lock: *SRWLOCK) callconv(.winapi) void;
pub extern "kernel32" fn ReleaseSRWLockExclusive(lock: *SRWLOCK) callconv(.winapi) void;

/// Returns an HRESULT. Windows 10 1607 or later.
pub extern "kernel32" fn SetThreadDescription(thread: HANDLE, name: [*:0]const u16) callconv(.winapi) i32;

pub const THREAD_START_ROUTINE = *const fn (
    lpParameter: ?*anyopaque,
) callconv(.winapi) DWORD;

pub extern "kernel32" fn CreateThread(
    lpThreadAttributes: ?*anyopaque,
    dwStackSize: SIZE_T,
    lpStartAddress: THREAD_START_ROUTINE,
    lpParameter: ?*anyopaque,
    dwCreationFlags: DWORD,
    lpThreadId: LPDWORD,
) callconv(.winapi) HANDLE;

pub extern "kernel32" fn WaitForSingleObject(
    hHandle: HANDLE,
    dwMilliseconds: DWORD,
) callconv(.winapi) DWORD;

pub extern "kernel32" fn Sleep(ms: DWORD) callconv(.winapi) void;
pub extern "kernel32" fn QueryPerformanceCounter(out: *i64) callconv(.winapi) i32;
pub extern "kernel32" fn QueryPerformanceFrequency(out: *i64) callconv(.winapi) i32;
pub extern "winmm" fn timeBeginPeriod(ms: u32) callconv(.winapi) u32;
pub extern "winmm" fn timeEndPeriod(ms: u32) callconv(.winapi) u32;

/// High-resolution clock, in ticks.
pub fn ticks() i64 {
    var t: i64 = 0;
    _ = QueryPerformanceCounter(&t);
    return t;
}

pub fn ticksPerSecond() i64 {
    var f: i64 = 0;
    _ = QueryPerformanceFrequency(&f);
    return f;
}

pub extern "kernel32" fn CloseHandle(
    hObject: HANDLE,
) callconv(.winapi) BOOL;
