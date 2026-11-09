const std = @import("std");
const builtin = @import("builtin");
const Window = @import("window.zig").Window;
const c = @import("c");
const vkResult = @import("vkResult.zig");
const PhysicalDevices = @import("physicalDevice.zig").PhysicalDevices;
const PhysicalDevice = @import("physicalDevice.zig").PhysicalDevice;
const check = vkResult.check;

// Validation layers are only enabled in Debug builds.
const enableValidationLayers = builtin.mode == .debug;
const validationLayers = [_][*:0]const u8{
    "VK_LAYER_KHRONOS_validation",
};

fn checkValidationLayerSupport(allocator: std.mem.Allocator) !bool {
    var layerCount: u32 = 0;
    try check(c.vkEnumerateInstanceLayerProperties(&layerCount, null));
    const availableLayers = try allocator.alloc(c.VkLayerProperties, layerCount);
    defer allocator.free(availableLayers);
    try check(c.vkEnumerateInstanceLayerProperties(&layerCount, availableLayers.ptr));

    for (validationLayers) |layerName| {
        const found = for (availableLayers[0..layerCount]) |*layer| {
            if (std.mem.eql(u8, std.mem.span(layerName), std.mem.sliceTo(&layer.layerName, 0))) break true;
        } else false;

        if (!found) {
            std.debug.print("[-] Validation layer {s} not available\n", .{layerName});
            return false;
        }
    }
    return true;
}

fn debugCallback(
    severity: c.VkDebugUtilsMessageSeverityFlagBitsEXT,
    messageType: c.VkDebugUtilsMessageTypeFlagsEXT,
    pCallbackData: [*c]const c.VkDebugUtilsMessengerCallbackDataEXT,
    pUserData: ?*anyopaque,
) callconv(.c) c.VkBool32 {
    _ = messageType;
    _ = pUserData;
    const level = if (severity >= c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT)
        "ERROR"
    else if (severity >= c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT)
        "WARNING"
    else
        "INFO";
    std.debug.print("[validation {s}] {s}\n", .{ level, std.mem.span(pCallbackData.*.pMessage) });
    return c.VK_FALSE; // VK_FALSE: don't abort the call that triggered the message
}

fn debugMessengerCreateInfo() c.VkDebugUtilsMessengerCreateInfoEXT {
    return .{
        .sType = c.VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
        .messageSeverity = c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT,
        .messageType = c.VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_TYPE_PERFORMANCE_BIT_EXT,
        .pfnUserCallback = debugCallback,
    };
}

const VulkanContext = struct {
    appInfo: ?c.VkApplicationInfo,
    instance: c.VkInstance,
    debugMessenger: c.VkDebugUtilsMessengerEXT,
    physicalDevice: PhysicalDevice,
};

pub const Engine = struct {
    allocator: std.mem.Allocator,
    window: ?*Window,
    context: VulkanContext,

    pub fn create(alloc: std.mem.Allocator, window: *Window) Engine {
        return .{
            .allocator = alloc,
            .window = window,
            .context = .{
                .appInfo = null,
                .instance = null,
                .debugMessenger = null,
                .physicalDevice = undefined, // set by selectPhysicalDevice() in initialize()
            },
        };
    }

    pub fn initialize(self: *Engine) !void {
        var extensionCount: u32 = 0;
        try check(c.vkEnumerateInstanceExtensionProperties(null, &extensionCount, null));
        std.debug.print("[+] Vulkan supports {d} extensions\n", .{extensionCount});
        try self.createVulkanInstance();
        try self.setupDebugMessenger();
        try self.selectPhysicalDevice();
    }

    pub fn clean(self: *Engine) void {
        if (enableValidationLayers) {
            // Extension function: not exported by vulkan-1.lib, loaded at runtime.
            const destroyDebugUtilsMessenger: c.PFN_vkDestroyDebugUtilsMessengerEXT =
                @ptrCast(c.vkGetInstanceProcAddr(self.context.instance, "vkDestroyDebugUtilsMessengerEXT"));
            if (destroyDebugUtilsMessenger) |destroy| destroy(self.context.instance, self.context.debugMessenger, null);
        }
        c.vkDestroyInstance(self.context.instance, null);
    }

    fn setupDebugMessenger(self: *Engine) !void {
        if (!enableValidationLayers) return;

        // Extension function: not exported by vulkan-1.lib, loaded at runtime.
        const createDebugUtilsMessenger: c.PFN_vkCreateDebugUtilsMessengerEXT =
            @ptrCast(c.vkGetInstanceProcAddr(self.context.instance, "vkCreateDebugUtilsMessengerEXT"));
        const createFn = createDebugUtilsMessenger orelse return error.ExtensionNotPresent;

        const createInfo = debugMessengerCreateInfo();
        try check(createFn(self.context.instance, &createInfo, null, &self.context.debugMessenger));
        std.debug.print("[*] Debug Messenger Created\n", .{});
    }

    fn selectPhysicalDevice(self: *Engine) !void {
        var physicalDeviceObj: PhysicalDevices = PhysicalDevices.init(self.allocator);
        defer physicalDeviceObj.deinit();
        try physicalDeviceObj.getDevices(self.context.instance);
        const device = physicalDeviceObj.pickBestDevice();
        std.debug.print("[*] Selecting as best device:\n", .{});
        device.getDetails();
        // Copy the struct by value: it stays valid after the deferred deinit() frees the list.
        self.context.physicalDevice = device.*;
    }

    fn createVulkanInstance(self: *Engine) !void {
        if (enableValidationLayers and !try checkValidationLayerSupport(self.allocator))
            return error.ValidationLayerNotAvailable;

        const extensions = [_][*:0]const u8{
            c.VK_KHR_SURFACE_EXTENSION_NAME,
            c.VK_KHR_WIN32_SURFACE_EXTENSION_NAME,
        } ++ if (enableValidationLayers) [_][*:0]const u8{c.VK_EXT_DEBUG_UTILS_EXTENSION_NAME} else [_][*:0]const u8{};
        const extensionCount: u32 = extensions.len;
        // Chained into the instance create info so vkCreateInstance and
        // vkDestroyInstance themselves are validated too.
        const debugCreateInfo = debugMessengerCreateInfo();
        const appInfo: c.VkApplicationInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_APPLICATION_INFO,
            .pNext = null,
            .pApplicationName = "Vulkan Engine",
            .pEngineName = "Vulkan Engine",
            .engineVersion = c.VK_MAKE_API_VERSION(0, 1, 0, 0),
            .apiVersion = c.VK_API_VERSION_1_3,
            .applicationVersion = c.VK_MAKE_API_VERSION(0, 1, 0, 0),
        };
        const createInfo: c.VkInstanceCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
            .pNext = if (enableValidationLayers) &debugCreateInfo else null,
            .pApplicationInfo = &appInfo,
            .enabledExtensionCount = extensionCount,
            .ppEnabledExtensionNames = &extensions,
            .enabledLayerCount = if (enableValidationLayers) validationLayers.len else 0,
            .ppEnabledLayerNames = if (enableValidationLayers) &validationLayers else null,
        };

        try check(c.vkCreateInstance(&createInfo, null, &self.context.instance));
        std.debug.print("[*] Vulkan Instance Created\n", .{});
    }
};
