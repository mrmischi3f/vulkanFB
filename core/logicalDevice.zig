const std = @import("std");
const c = @import("c");
const check = @import("vkResult.zig").check;
const PhysicalDevice = @import("physicalDevice.zig").PhysicalDevice;

pub const LogicalDevice = struct {
    deviceHandler: c.VkDevice,
    deviceQueue: c.VkQueue,
    queueFamilyIndex: u32,

    pub fn init(allocator: std.mem.Allocator, physicalDevice: PhysicalDevice, surface: c.VkSurfaceKHR) !LogicalDevice {
        var logicalDevice: LogicalDevice = std.mem.zeroes(LogicalDevice);

        var queueFamilyCount: u32 = 0;
        c.vkGetPhysicalDeviceQueueFamilyProperties2(physicalDevice.deviceHandler, &queueFamilyCount, null);
        const queueFamilies = try allocator.alloc(c.VkQueueFamilyProperties, queueFamilyCount);
        defer allocator.free(queueFamilies);
        c.vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice.deviceHandler, &queueFamilyCount, queueFamilies.ptr);
        const queueFamily: u32 = for (queueFamilies, 0..) |family, i| {
            var presentSupport: c.VkBool32 = c.VK_FALSE;
            try check(c.vkGetPhysicalDeviceSurfaceSupportKHR(physicalDevice.deviceHandler, @intCast(i), surface, &presentSupport));
            if (family.queueFlags & c.VK_QUEUE_GRAPHICS_BIT != 0 and presentSupport == c.VK_TRUE) break @intCast(i);
        } else return error.NoGraphicsQueue;
        // Saving the queue index
        logicalDevice.queueFamilyIndex = queueFamily;

        const qfpriorities: f32 = 1.0;
        const queueCreateInfo = c.VkDeviceQueueCreateInfo{
            .sType = c.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
            .queueFamilyIndex = queueFamily,
            .queueCount = 1,
            .pQueuePriorities = &qfpriorities,
        };

        // Create the logical device!!!!
        const deviceExtensions = [_][*:0]const u8{
            c.VK_KHR_SWAPCHAIN_EXTENSION_NAME,
        };

        var enabledVk12Features: c.VkPhysicalDeviceVulkan12Features = .{
            .sType = c.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
            .descriptorIndexing = c.VK_TRUE,
            .shaderSampledImageArrayNonUniformIndexing = c.VK_TRUE,
            .descriptorBindingVariableDescriptorCount = c.VK_TRUE,
            .runtimeDescriptorArray = c.VK_TRUE,
            .bufferDeviceAddress = c.VK_TRUE,
        };
        const enabledVk13Features: c.VkPhysicalDeviceVulkan13Features = .{
            .sType = c.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
            .pNext = &enabledVk12Features,
            .synchronization2 = c.VK_TRUE,
            .dynamicRendering = c.VK_TRUE,
        };
        const enabledVk10Features: c.VkPhysicalDeviceFeatures = .{ .samplerAnisotropy = c.VK_TRUE };

        const deviceCI: c.VkDeviceCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
            .pNext = &enabledVk13Features,
            .queueCreateInfoCount = 1,
            .pQueueCreateInfos = &queueCreateInfo,
            .enabledExtensionCount = deviceExtensions.len,
            .ppEnabledExtensionNames = &deviceExtensions,
            .pEnabledFeatures = &enabledVk10Features,
        };

        try check(c.vkCreateDevice(
            physicalDevice.deviceHandler,
            &deviceCI,
            null,
            &logicalDevice.deviceHandler,
        ));

        // Getting the Device Queue
        c.vkGetDeviceQueue(logicalDevice.deviceHandler, logicalDevice.queueFamilyIndex, 0, &logicalDevice.deviceQueue);
        return logicalDevice;
    }

    pub fn isInit(self: LogicalDevice) bool {
        return self.deviceHandler != null and self.deviceQueue != null;
    }
};
