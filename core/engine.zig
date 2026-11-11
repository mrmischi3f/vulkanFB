const std = @import("std");
const builtin = @import("builtin");
const Window = @import("../window.zig").Window;
const c = @import("c");
const vkResult = @import("vkResult.zig");
const PhysicalDevices = @import("physicalDevice.zig").PhysicalDevices;
const PhysicalDevice = @import("physicalDevice.zig").PhysicalDevice;
const LogicalDevice = @import("logicalDevice.zig").LogicalDevice;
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
    appInfo: c.VkApplicationInfo,
    instance: c.VkInstance,
    surface: c.VkSurfaceKHR,
    surfaceCapabilities: c.VkSurfaceCapabilitiesKHR,
    debugMessenger: c.VkDebugUtilsMessengerEXT,
    physicalDevice: PhysicalDevice,
    logicalDevice: LogicalDevice,
    vmaAlloc: c.VmaAllocator,
    swapchain: c.VkSwapchainKHR,
    swapchainImages: []c.VkImage,
    swapchainImageViews: []c.VkImageView,
};

pub const Engine = struct {
    allocator: std.mem.Allocator,
    window: ?*Window,
    context: VulkanContext,
    frameFlightCount: i32 = 2,

    pub fn create(alloc: std.mem.Allocator, window: *Window) Engine {
        return .{
            .allocator = alloc,
            .window = window,
            .context = .{
                .appInfo = .{}, // zero-initialized: not optional, so it can't be null
                .instance = null,
                .surface = null,
                .surfaceCapabilities = std.mem.zeroes(c.VkSurfaceCapabilitiesKHR),
                .debugMessenger = null,
                .physicalDevice = undefined, // set by selectPhysicalDevice() in initialize()
                .logicalDevice = std.mem.zeroes(LogicalDevice),
                .vmaAlloc = null,
                .swapchain = null,
                .swapchainImages = &.{},
                .swapchainImageViews = &.{},
            },
        };
    }

    pub fn initialize(self: *Engine) !void {
        var extensionCount: u32 = 0;
        try check(c.vkEnumerateInstanceExtensionProperties(null, &extensionCount, null));
        std.debug.print("[+] Vulkan supports {d} extensions\n", .{extensionCount});
        try self.createVulkanInstance();
        try self.createVulkanSurface();
        try self.setupDebugMessenger();
        try self.selectPhysicalDevice();
        try self.createLogicalDevice();
        try self.createVMA();
        try self.createSwapchain();
        try self.createSwapchainImagesViews();
    }

    pub fn render(self: Engine) void {
        _ = self;
    }

    pub fn clean(self: *Engine) void {
        if (enableValidationLayers) {
            // Extension function: not exported by vulkan-1.lib, loaded at runtime.
            const destroyDebugUtilsMessenger: c.PFN_vkDestroyDebugUtilsMessengerEXT =
                @ptrCast(c.vkGetInstanceProcAddr(self.context.instance, "vkDestroyDebugUtilsMessengerEXT"));
            if (destroyDebugUtilsMessenger) |destroy| destroy(self.context.instance, self.context.debugMessenger, null);
        }

        for (self.context.swapchainImageViews) |imageView| {
            c.vkDestroyImageView(self.context.logicalDevice.deviceHandler, imageView, null);
        }

        self.allocator.free(self.context.swapchainImageViews);
        self.allocator.free(self.context.swapchainImages);

        c.vkDestroySwapchainKHR(self.context.logicalDevice.deviceHandler, self.context.swapchain, null);
        c.vkDestroyDevice(self.context.logicalDevice.deviceHandler, null);
        c.vkDestroySurfaceKHR(self.context.instance, self.context.surface, null);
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

    fn createVulkanSurface(self: *Engine) !void {
        const createSurfaceInfo: c.VkWin32SurfaceCreateInfoKHR = .{
            .sType = c.VK_STRUCTURE_TYPE_WIN32_SURFACE_CREATE_INFO_KHR,
            .flags = 0,
            .pNext = null,
            .hinstance = self.window.?.instance,
            .hwnd = self.window.?.hwnd,
        };

        try check(c.vkCreateWin32SurfaceKHR(self.context.instance, &createSurfaceInfo, null, &self.context.surface));
        std.debug.print("[*] Surface created\n", .{});
    }

    fn createLogicalDevice(self: *Engine) !void {
        // Loking for a graphical queue
        self.context.logicalDevice = try LogicalDevice.init(self.allocator, self.context.physicalDevice);
        if (self.context.logicalDevice.isInit()) {
            std.debug.print("[*] Logical device created\n", .{});
        }
    }

    fn createVMA(self: *Engine) !void {
        const allocatorInfo: c.VmaAllocatorCreateInfo = .{
            .physicalDevice = self.context.physicalDevice.deviceHandler,
            .device = self.context.logicalDevice.deviceHandler,
            .instance = self.context.instance,
            .vulkanApiVersion = c.VK_API_VERSION_1_3,
        };
        try check(c.vmaCreateAllocator(&allocatorInfo, &self.context.vmaAlloc));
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

    fn createSwapchain(self: *Engine) !void {
        var surfaceCapabilities: c.VkSurfaceCapabilitiesKHR = .{};
        try check(c.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(self.context.physicalDevice.deviceHandler, self.context.surface, &surfaceCapabilities));
        self.context.surfaceCapabilities = surfaceCapabilities;
        const imageFormat: c.VkFormat = c.VK_FORMAT_B8G8R8A8_SRGB;
        const swapchainCreateInfo: c.VkSwapchainCreateInfoKHR = .{
            .sType = c.VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
            .surface = self.context.surface,
            .minImageCount = surfaceCapabilities.minImageCount,
            .imageFormat = imageFormat,
            .imageColorSpace = c.VK_COLORSPACE_SRGB_NONLINEAR_KHR,
            .imageExtent = surfaceCapabilities.currentExtent,
            .imageArrayLayers = 1,
            .imageUsage = c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,
            .preTransform = c.VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR,
            .compositeAlpha = c.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,
            .presentMode = c.VK_PRESENT_MODE_FIFO_KHR,
        };
        try check(c.vkCreateSwapchainKHR(
            self.context.logicalDevice.deviceHandler,
            &swapchainCreateInfo,
            null,
            &self.context.swapchain,
        ));
        std.debug.print("[*] Swapchain created\n", .{});
    }

    fn createSwapchainImagesViews(self: *Engine) !void {
        // Get the swapchain images first
        var imageCount: u32 = 0;
        try check(c.vkGetSwapchainImagesKHR(self.context.logicalDevice.deviceHandler, self.context.swapchain, &imageCount, null));
        self.context.swapchainImages = try self.allocator.alloc(c.VkImage, imageCount);
        try check(c.vkGetSwapchainImagesKHR(self.context.logicalDevice.deviceHandler, self.context.swapchain, &imageCount, self.context.swapchainImages.ptr));
        // Create image views for each image??
        self.context.swapchainImageViews = try self.allocator.alloc(c.VkImageView, self.context.swapchainImages.len);
        const componentsInfo: c.VkComponentMapping = .{
            .r = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .g = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .b = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .a = c.VK_COMPONENT_SWIZZLE_IDENTITY,
        };

        const resourceRange: c.VkImageSubresourceRange = .{
            .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
            .baseMipLevel = 0,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = 1,
        };

        for (self.context.swapchainImageViews, 0..) |*imageView, index| {
            const imageViewCreateInfo: c.VkImageViewCreateInfo = .{
                .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
                .image = self.context.swapchainImages[index],
                .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
                .format = c.VK_FORMAT_B8G8R8A8_SRGB,
                .components = componentsInfo,
                .subresourceRange = resourceRange,
            };
            try check(c.vkCreateImageView(self.context.logicalDevice.deviceHandler, &imageViewCreateInfo, null, imageView));
            std.debug.print("[*] ImageView created\n", .{});
        }
    }
};
