const std = @import("std");
const c = @import("c");
const check = @import("vkResult.zig").check;

pub const PhysicalDeviceError = error{
    NoPhysicalDevices,
};

pub const PhysicalDevice = struct {
    deviceHandler: c.VkPhysicalDevice,
    deviceProperties: c.VkPhysicalDeviceProperties,

    pub fn init(deviceHandler: c.VkPhysicalDevice) PhysicalDevice {
        var properties: c.VkPhysicalDeviceProperties2 = .{ .sType = c.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2 };
        c.vkGetPhysicalDeviceProperties2(deviceHandler, &properties);
        return .{
            .deviceHandler = deviceHandler,
            .deviceProperties = properties.properties,
        };
    }

    pub fn getDetails(self: PhysicalDevice) void {
        std.debug.print("Device Properties:\n {s}\n", .{std.mem.sliceTo(&self.deviceProperties.deviceName, 0)});
    }
};

pub const PhysicalDevices = struct {
    allocator: std.mem.Allocator,
    devices: []PhysicalDevice = &.{},

    pub fn init(alloc: std.mem.Allocator) PhysicalDevices {
        return .{
            .allocator = alloc,
        };
    }

    pub fn deinit(self: *PhysicalDevices) void {
        self.allocator.free(self.devices);
    }

    pub fn getDevices(self: *PhysicalDevices, instance: c.VkInstance) !void {
        var deviceCount: u32 = 0;
        try check(c.vkEnumeratePhysicalDevices(
            instance,
            &deviceCount,
            null,
        ));
        if (deviceCount == 0) {
            std.debug.print("[!] No physical devices found\n", .{});
            return PhysicalDeviceError.NoPhysicalDevices;
        }
        std.debug.print("Found {d} devices\n", .{deviceCount});

        const deviceHandlers = try self.allocator.alloc(c.VkPhysicalDevice, deviceCount);
        defer self.allocator.free(deviceHandlers);
        try check(c.vkEnumeratePhysicalDevices(instance, &deviceCount, deviceHandlers.ptr));

        // Sized from the second call: the count it returns is the one that's filled in
        self.devices = try self.allocator.alloc(PhysicalDevice, deviceCount);
        for (deviceHandlers[0..deviceCount], self.devices) |handle, *device| {
            device.* = PhysicalDevice.init(handle);
        }
    }

    pub fn pickBestDevice(self: *PhysicalDevices) *PhysicalDevice {
        for (self.devices) |*device| {
            if (device.deviceProperties.deviceType == c.VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) return device;
        }
        return &self.devices[0];
    }
};
