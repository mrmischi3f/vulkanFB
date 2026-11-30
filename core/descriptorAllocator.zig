const std = @import("std");
const c = @import("c");
const check = @import("vkResult.zig").check;

/// How many descriptors of one type each set needs, e.g. 1 combined image sampler.
pub const PoolRatio = struct {
    type: c.VkDescriptorType,
    perSet: u32,
};

/// Hands out descriptor sets, creating another pool whenever the current one is full,
/// so the number of sets isn't capped by a single pool's size. Each new pool is twice
/// the size of the previous one (up to maxSetsPerPool). Sets are freed all at once in deinit().
pub const DescriptorAllocator = struct {
    allocator: std.mem.Allocator,
    device: c.VkDevice = null, // set before the first allocate()
    ratios: []const PoolRatio, // must outlive the allocator (e.g. a const array)
    pools: std.ArrayList(c.VkDescriptorPool) = .empty,
    setsPerPool: u32 = 64,

    const maxSetsPerPool = 4096;

    pub fn deinit(self: *DescriptorAllocator) void {
        for (self.pools.items) |pool| c.vkDestroyDescriptorPool(self.device, pool, null);
        self.pools.deinit(self.allocator);
    }

    pub fn allocate(self: *DescriptorAllocator, layout: c.VkDescriptorSetLayout) !c.VkDescriptorSet {
        if (self.pools.items.len > 0) {
            if (try self.tryAllocate(self.pools.getLast(), layout)) |set| return set;
        }
        // No pool yet, or the current one is full
        try self.addPool();
        return (try self.tryAllocate(self.pools.getLast(), layout)) orelse error.DescriptorAllocationFailed;
    }

    /// null when the pool is full; any other failure is an error.
    fn tryAllocate(self: *DescriptorAllocator, pool: c.VkDescriptorPool, layout: c.VkDescriptorSetLayout) !?c.VkDescriptorSet {
        const allocInfo: c.VkDescriptorSetAllocateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
            .descriptorPool = pool,
            .descriptorSetCount = 1,
            .pSetLayouts = &layout,
        };
        var set: c.VkDescriptorSet = null;
        const result = c.vkAllocateDescriptorSets(self.device, &allocInfo, &set);
        if (result == c.VK_ERROR_OUT_OF_POOL_MEMORY or result == c.VK_ERROR_FRAGMENTED_POOL) return null;
        try check(result);
        return set;
    }

    fn addPool(self: *DescriptorAllocator) !void {
        var sizes: [8]c.VkDescriptorPoolSize = undefined;
        std.debug.assert(self.ratios.len <= sizes.len);
        for (self.ratios, sizes[0..self.ratios.len]) |ratio, *size| {
            size.* = .{ .type = ratio.type, .descriptorCount = ratio.perSet * self.setsPerPool };
        }
        const poolInfo: c.VkDescriptorPoolCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
            .maxSets = self.setsPerPool,
            .poolSizeCount = @intCast(self.ratios.len),
            .pPoolSizes = &sizes,
        };
        var pool: c.VkDescriptorPool = null;
        try check(c.vkCreateDescriptorPool(self.device, &poolInfo, null, &pool));
        errdefer c.vkDestroyDescriptorPool(self.device, pool, null);
        try self.pools.append(self.allocator, pool);

        self.setsPerPool = @min(self.setsPerPool * 2, maxSetsPerPool);
    }
};
