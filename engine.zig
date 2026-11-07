const std = @import("std");
const Window = @import("window.zig").Window;
const c = @import("c");

pub const VkError = error{
    OutOfHostMemory,
    OutOfDeviceMemory,
    InitializationFailed,
    DeviceLost,
    MemoryMapFailed,
    LayerNotPresent,
    ExtensionNotPresent,
    FeatureNotPresent,
    IncompatibleDriver,
    TooManyObjects,
    FormatNotSupported,
    FragmentedPool,
    SurfaceLost,
    NativeWindowInUse,
    OutOfDate,
    IncompatibleDisplay,
    ValidationFailed,
    Unknown,
};

/// Returns the VkResult on success codes (VK_SUCCESS, VK_SUBOPTIMAL_KHR,
/// VK_NOT_READY, VK_TIMEOUT, ...) and an error for anything negative.
pub fn vkCheck(result: c.VkResult) VkError!c.VkResult {
    if (result >= 0) return result; // all success codes are >= 0

    return switch (result) {
        c.VK_ERROR_OUT_OF_HOST_MEMORY => error.OutOfHostMemory,
        c.VK_ERROR_OUT_OF_DEVICE_MEMORY => error.OutOfDeviceMemory,
        c.VK_ERROR_INITIALIZATION_FAILED => error.InitializationFailed,
        c.VK_ERROR_DEVICE_LOST => error.DeviceLost,
        c.VK_ERROR_MEMORY_MAP_FAILED => error.MemoryMapFailed,
        c.VK_ERROR_LAYER_NOT_PRESENT => error.LayerNotPresent,
        c.VK_ERROR_EXTENSION_NOT_PRESENT => error.ExtensionNotPresent,
        c.VK_ERROR_FEATURE_NOT_PRESENT => error.FeatureNotPresent,
        c.VK_ERROR_INCOMPATIBLE_DRIVER => error.IncompatibleDriver,
        c.VK_ERROR_TOO_MANY_OBJECTS => error.TooManyObjects,
        c.VK_ERROR_FORMAT_NOT_SUPPORTED => error.FormatNotSupported,
        c.VK_ERROR_FRAGMENTED_POOL => error.FragmentedPool,
        c.VK_ERROR_SURFACE_LOST_KHR => error.SurfaceLost,
        c.VK_ERROR_NATIVE_WINDOW_IN_USE_KHR => error.NativeWindowInUse,
        c.VK_ERROR_OUT_OF_DATE_KHR => error.OutOfDate,
        c.VK_ERROR_INCOMPATIBLE_DISPLAY_KHR => error.IncompatibleDisplay,
        c.VK_ERROR_VALIDATION_FAILED_EXT => error.ValidationFailed,
        else => error.Unknown,
    };
}

/// For calls where you only care about success/failure.
pub fn check(result: c.VkResult) VkError!void {
    _ = try vkCheck(result);
}

pub const Engine = struct {
    allocator: std.mem.Allocator,
    window: ?*Window,

    pub fn create(alloc: std.mem.Allocator, window: *Window) Engine {
        return .{
            .allocator = alloc,
            .window = window,
        };
    }

    pub fn initialize(self: Engine) !void {
        _ = self;
        var extensionCount: u32 = 0;
        try check(c.vkEnumerateInstanceExtensionProperties(null, &extensionCount, null));
        std.debug.print("[+] Vulkan supports {d} extensions\n", .{extensionCount});
    }
};
