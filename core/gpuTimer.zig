const std = @import("std");
const c = @import("c");
const check = @import("vkResult.zig").check;

/// Measures how long the GPU spends on each frame with timestamp queries.
/// Each frame in flight has its own pair of queries (start, end). A slot's result is
/// read back right after its fence has been waited on, so reading never stalls; the
/// value shown is therefore a couple of frames old.
pub const GpuTimer = struct {
    pool: c.VkQueryPool = null, // null: timestamps unsupported, everything is a no-op
    nsPerTick: f32 = 0,
    validMask: u64 = 0,
    written: [maxSlots]bool = @splat(false),
    lastMs: ?f32 = null,

    const maxSlots = 8;

    pub fn init(device: c.VkDevice, physicalDevice: c.VkPhysicalDevice, properties: c.VkPhysicalDeviceProperties, queueFamilyIndex: u32, slots: u32) !GpuTimer {
        std.debug.assert(slots <= maxSlots);

        // The queue must support timestamps (validBits > 0), and the device must report a tick length
        var familyCount: u32 = 0;
        c.vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice, &familyCount, null);
        var families: [32]c.VkQueueFamilyProperties = undefined;
        familyCount = @min(familyCount, families.len);
        c.vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice, &familyCount, &families);
        const validBits = families[queueFamilyIndex].timestampValidBits;
        const nsPerTick = properties.limits.timestampPeriod;
        if (validBits == 0 or nsPerTick == 0) {
            std.debug.print("[-] GPU timestamps not supported on this queue: GPU timing disabled\n", .{});
            return .{};
        }

        var timer: GpuTimer = .{
            .nsPerTick = nsPerTick,
            .validMask = if (validBits >= 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(validBits)) - 1,
        };
        const poolInfo: c.VkQueryPoolCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO,
            .queryType = c.VK_QUERY_TYPE_TIMESTAMP,
            .queryCount = slots * 2,
        };
        try check(c.vkCreateQueryPool(device, &poolInfo, null, &timer.pool));
        return timer;
    }

    pub fn deinit(self: *GpuTimer, device: c.VkDevice) void {
        if (self.pool != null) c.vkDestroyQueryPool(device, self.pool, null);
        self.pool = null;
    }

    /// Call after waiting on `slot`'s fence: reads the frame that slot last ran.
    pub fn collect(self: *GpuTimer, device: c.VkDevice, slot: u32) void {
        if (self.pool == null or !self.written[slot]) return;
        var ticks: [2]u64 = undefined;
        const result = c.vkGetQueryPoolResults(device, self.pool, slot * 2, 2, @sizeOf([2]u64), &ticks, @sizeOf(u64), c.VK_QUERY_RESULT_64_BIT);
        if (result != c.VK_SUCCESS) return; // VK_NOT_READY: keep the previous value
        const elapsed = (ticks[1] -% ticks[0]) & self.validMask;
        self.lastMs = @as(f32, @floatFromInt(elapsed)) * self.nsPerTick / 1e6;
    }

    /// First thing in the command buffer (outside any rendering scope).
    pub fn begin(self: *GpuTimer, cmd: c.VkCommandBuffer, slot: u32) void {
        if (self.pool == null) return;
        c.vkCmdResetQueryPool(cmd, self.pool, slot * 2, 2);
        c.vkCmdWriteTimestamp2(cmd, c.VK_PIPELINE_STAGE_2_TOP_OF_PIPE_BIT, self.pool, slot * 2);
    }

    /// Last thing in the command buffer: written once all previous commands are done.
    pub fn end(self: *GpuTimer, cmd: c.VkCommandBuffer, slot: u32) void {
        if (self.pool == null) return;
        c.vkCmdWriteTimestamp2(cmd, c.VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT, self.pool, slot * 2 + 1);
        self.written[slot] = true;
    }
};
