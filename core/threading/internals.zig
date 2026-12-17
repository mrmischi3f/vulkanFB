const std = @import("std");

pub const HANDLE = ?*anyopaque;
pub const SIZE_T = usize;
pub const DWORD = u32;
pub const LPDWORD = ?*DWORD;
pub const BOOL = bool;
pub const INFINITE = 0xFFFFFFFF;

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

pub extern "kernel32" fn CloseHandle(
    hObject: HANDLE,
) callconv(.winapi) BOOL;
