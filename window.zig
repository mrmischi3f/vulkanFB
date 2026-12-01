const std = @import("std");
const event = @import("core/events/event.zig");

const WORD = u16;
const DWORD = u32;
const HWND = ?*anyopaque;
const HINSTANCE = ?*anyopaque;
const HANDLE = ?*anyopaque;
const WPARAM = usize;
const LPARAM = isize;
const LRESULT = isize;
const LPCSTR = [*:0]const u8;
const LPSTR = [*]u8;

const WNDPROC = *const fn (
    HWND,
    u32,
    WPARAM,
    LPARAM,
) callconv(.winapi) LRESULT;

const WNDCLASSEXW = extern struct {
    cbSize: u32 = @sizeOf(WNDCLASSEXW),
    style: u32 = 0,
    lpfnWndProc: WNDPROC,
    cbClsExtra: i32 = 0,
    cbWndExtra: i32 = 0,
    hInstance: HINSTANCE = null,
    hIcon: HANDLE = null,
    hCursor: HANDLE = null,
    hbrBackground: HANDLE = null,
    lpszMenuName: ?[*:0]const u16 = null,
    lpszClassName: [*:0]const u16,
    hIconSm: HANDLE = null,
};

const POINT = extern struct {
    x: i32,
    y: i32,
};

pub const MSG = extern struct {
    hwnd: HWND,
    message: u32,
    wParam: WPARAM,
    lParam: LPARAM,
    time: u32,
    pt: POINT,
    lPrivate: u32,
};

const OPENFILENAMEA = extern struct {
    lStructSize: u32 = @sizeOf(OPENFILENAMEA),
    hwndOwner: HWND,
    hInstance: HINSTANCE = null,
    lpstrFilter: ?LPCSTR = null,
    lpstrCustomFilter: ?LPSTR = null,
    nMaxCustFilter: DWORD = 0,
    nFilterIndex: DWORD = 0,
    lpstrFile: ?LPSTR,
    nMaxFile: DWORD,
    lpstrFileTitle: ?LPSTR = null,
    nMaxFileTitle: DWORD = 0,
    lpstrInitialDir: ?LPCSTR = null,
    lpstrTitle: ?LPCSTR,
    Flags: DWORD = 0,
    nFileOffset: WORD = 0,
    nFileExtension: WORD = 0,
    lpstrDefExt: ?LPCSTR = null,
    lCustData: LPARAM = 0,
    lpfnHook: ?*anyopaque = null,
    lpTemplateName: ?LPCSTR = null,
    pvReserved: ?*anyopaque = null,
    dwReserved: DWORD = 0,
    FlagsEx: DWORD = 0,
};

const WM_SIZE = 0x0005;

var g_resized = false;
var g_width: u32 = 0;
var g_height: u32 = 0;

extern "kernel32" fn GetModuleHandleW(
    ?[*:0]const u16,
) callconv(.winapi) HINSTANCE;

extern "user32" fn RegisterClassExW(
    *const WNDCLASSEXW,
) callconv(.winapi) u16;

extern "user32" fn CreateWindowExW(
    ex_style: u32,
    class_name: [*:0]const u16,
    window_name: [*:0]const u16,
    style: u32,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    parent: HWND,
    menu: HANDLE,
    instance: HINSTANCE,
    param: ?*anyopaque,
) callconv(.winapi) HWND;

extern "user32" fn ShowWindow(
    HWND,
    i32,
) callconv(.winapi) i32;

extern "user32" fn UpdateWindow(
    HWND,
) callconv(.winapi) i32;

extern "c" fn cImGui_WndProcHandler(HWND, u32, WPARAM, LPARAM) callconv(.c) LRESULT;

extern "user32" fn DefWindowProcW(
    HWND,
    u32,
    WPARAM,
    LPARAM,
) callconv(.winapi) LRESULT;

extern "user32" fn TranslateMessage(
    *const MSG,
) callconv(.winapi) i32;

extern "user32" fn DispatchMessageW(
    *const MSG,
) callconv(.winapi) LRESULT;

extern "user32" fn PeekMessageW(
    *MSG,
    HWND,
    u32,
    u32,
    u32,
) callconv(.winapi) i32;

extern "comdlg32" fn GetOpenFileNameA(
    *OPENFILENAMEA,
) callconv(.winapi) i32;

extern "comdlg32" fn CommDlgExtendedError() callconv(.winapi) i32;

extern "user32" fn PostQuitMessage(
    i32,
) callconv(.winapi) void;

extern "user32" fn DestroyWindow(
    HWND,
) callconv(.winapi) void;

extern "user32" fn SetCapture(HWND) callconv(.winapi) HWND;
extern "user32" fn ReleaseCapture() callconv(.winapi) i32;

extern "user32" fn LoadCursorW(HINSTANCE, usize) callconv(.winapi) HANDLE;

const IDC_ARROW: usize = 32512;

const WM_DESTROY = 0x0002;
const WM_CLOSE = 0x0010;
const WM_KILLFOCUS = 0x0008;
const WM_RBUTTONDOWN = 0x0204;
const WM_RBUTTONUP = 0x0205;
const PM_REMOVE = 0x0001;

const WS_OVERLAPPEDWINDOW = 0x00CF0000;
const CW_USEDEFAULT: i32 = @bitCast(@as(u32, 0x80000000));
const SW_SHOWDEFAULT = 10;

const OFN_NOCHANGEDIR = 0x00000008;
const OFN_PATHMUSTEXIST = 0x00000800;
const OFN_FILEMUSTEXIST = 0x00001000;

var g_should_close = false;
// WM_KILLFOCUS is sent straight to wndProc, never through the message queue,
// so pollEvents() can't see it: wndProc flags it and pollEvents() turns it into an event.
var g_focus_lost = false;

fn wndProc(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) callconv(.winapi) LRESULT {
    if (cImGui_WndProcHandler(hwnd, msg, wparam, lparam) != 0) return 1;

    switch (msg) {
        // Clicking X: only flag it. Letting DefWindowProc destroy the window here
        // would kill the HWND while the Vulkan surface still uses it; main()
        // destroys it via Window.close() after Engine.clean().
        WM_CLOSE => {
            g_should_close = true;
            return 0;
        },
        WM_DESTROY => {
            g_should_close = true;
            PostQuitMessage(0);
            return 0;
        },
        // Capture the mouse while the right button is held (mouse look): we keep
        // getting WM_MOUSEMOVE outside the window, and the WM_RBUTTONUP too.
        WM_RBUTTONDOWN => {
            _ = SetCapture(hwnd);
            return DefWindowProcW(hwnd, msg, wparam, lparam);
        },
        WM_RBUTTONUP => {
            _ = ReleaseCapture();
            return DefWindowProcW(hwnd, msg, wparam, lparam);
        },
        WM_KILLFOCUS => {
            g_focus_lost = true;
            return DefWindowProcW(hwnd, msg, wparam, lparam);
        },
        WM_SIZE => {
            const l: usize = @bitCast(lparam);
            g_width = @intCast(l & 0xFFFF);
            g_height = @intCast((l >> 16) & 0xFFFF);
            g_resized = true;
            return 0;
        },
        else => return DefWindowProcW(hwnd, msg, wparam, lparam),
    }
}

pub const Window = struct {
    allocator: std.mem.Allocator,
    width: i32,
    height: i32,
    title: []const u8,
    instance: HINSTANCE,

    hwnd: HWND = null,
    // Events from the last pollEvents(); reused every frame
    events: std.ArrayList(event.Event) = .empty,

    pub fn init(
        allocator: std.mem.Allocator,
        width: i32,
        height: i32,
        title: []const u8,
    ) Window {
        return .{
            .allocator = allocator,
            .width = width,
            .height = height,
            .title = title,
            .instance = GetModuleHandleW(null),
        };
    }

    pub fn create(self: *Window) !void {
        const instance = self.instance;

        const class_name =
            try std.unicode.utf8ToUtf16LeAllocZ(
                self.allocator,
                "ZigWindowClass",
            );
        defer self.allocator.free(class_name);

        const title_utf16 =
            try std.unicode.utf8ToUtf16LeAllocZ(
                self.allocator,
                self.title,
            );
        defer self.allocator.free(title_utf16);

        const wc = WNDCLASSEXW{
            .lpfnWndProc = wndProc,
            .hInstance = instance,
            .hCursor = LoadCursorW(null, IDC_ARROW),
            .lpszClassName = class_name.ptr,
        };

        if (RegisterClassExW(&wc) == 0)
            return error.RegisterClassFailed;

        self.hwnd = CreateWindowExW(
            0,
            class_name.ptr,
            title_utf16.ptr,
            WS_OVERLAPPEDWINDOW,
            CW_USEDEFAULT,
            CW_USEDEFAULT,
            self.width,
            self.height,
            null,
            null,
            instance,
            null,
        ) orelse return error.CreateWindowFailed;

        _ = ShowWindow(
            self.hwnd,
            SW_SHOWDEFAULT,
        );

        _ = UpdateWindow(
            self.hwnd,
        );
    }

    /// Every event since the last call, in order. Empty if nothing happened.
    /// The slice is only valid until the next pollEvents().
    pub fn pollEvents(
        self: *Window,
    ) ![]const event.Event {
        self.events.clearRetainingCapacity();

        var msg: MSG = undefined;

        while (PeekMessageW(
            &msg,
            null,
            0,
            0,
            PM_REMOVE,
        ) != 0) {
            _ = TranslateMessage(&msg);
            _ = DispatchMessageW(&msg);
            if (event.fromMessage(&msg)) |ev| {
                try self.events.append(self.allocator, ev);
            }
        }
        if (g_focus_lost) {
            g_focus_lost = false;
            try self.events.append(self.allocator, .focus_lost);
        }
        return self.events.items;
    }

    pub fn shouldClose(
        self: *Window,
    ) bool {
        _ = self;
        return g_should_close;
    }

    pub fn triggerClose(self: *Window) void {
        _ = self;
        g_should_close = true;
    }

    /// Shows the Windows "Open" dialog. Returns the chosen file's full path (caller owns it),
    /// error.DialogCancelled if the user closed it, error.DialogFailed otherwise.
    pub fn openFiles(self: *const Window, allocator: std.mem.Allocator, title: [*:0]const u8) ![:0]u8 {
        var filename: [1024]u8 = @splat(0);
        var fileOpt: OPENFILENAMEA = .{
            .hwndOwner = self.hwnd,
            .lpstrFile = &filename,
            .nMaxFile = filename.len,
            .lpstrTitle = title,
            // NOCHANGEDIR: otherwise the dialog moves the working directory to the folder
            // the user browsed to, and every relative path (models/, shaders, imgui.ini) breaks
            .Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR,
        };

        const res = GetOpenFileNameA(&fileOpt);
        if (res == 0) {
            const err = CommDlgExtendedError();
            if (err == 0) {
                return error.DialogCancelled; // user closed/cancelled: not a failure
            }
            std.debug.print("Error while opening File Dialog {d}\n", .{err});
            return error.DialogFailed;
        }

        const path = std.mem.sliceTo(&filename, 0);
        return try allocator.dupeSentinel(u8, path, 0);
    }

    pub fn close(self: *Window) void {
        self.events.deinit(self.allocator);
        DestroyWindow(self.hwnd);
    }

    pub fn wasResized(self: *Window) bool {
        _ = self;
        return g_resized;
    }

    pub fn clearResized(self: *Window) void {
        _ = self;
        g_resized = false;
    }

    pub fn isMinimized(self: *Window) bool {
        _ = self;
        return g_width == 0 or g_height == 0;
    }
};
