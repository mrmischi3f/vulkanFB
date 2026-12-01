const std = @import("std");
const c = @import("c");
const check = @import("vkResult.zig").check;
const LogicalDevice = @import("logicalDevice.zig").LogicalDevice;

/// Per-frame-in-flight resources: one command buffer to record into, the semaphore
/// signalled when its swapchain image is acquired, and the fence signalled when the GPU
/// has finished the frame.
pub const FrameData = struct {
    commandPool: c.VkCommandPool,
    commandBuffer: c.VkCommandBuffer,
    swapchainSemaphore: c.VkSemaphore,
    renderFence: c.VkFence,

    pub fn init(device: LogicalDevice) !FrameData {
        const dev = device.deviceHandler;
        var frameData = std.mem.zeroes(FrameData);

        const commandPoolInfo: c.VkCommandPoolCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
            .flags = c.VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
            .queueFamilyIndex = device.queueFamilyIndex,
        };
        try check(c.vkCreateCommandPool(dev, &commandPoolInfo, null, &frameData.commandPool));
        // Destroying the pool also frees the command buffer allocated from it
        errdefer c.vkDestroyCommandPool(dev, frameData.commandPool, null);

        const commandBufferAllocateInfo: c.VkCommandBufferAllocateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            .commandPool = frameData.commandPool,
            .commandBufferCount = 1,
            .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
        };
        try check(c.vkAllocateCommandBuffers(dev, &commandBufferAllocateInfo, &frameData.commandBuffer));

        const semaphoreInfo: c.VkSemaphoreCreateInfo = .{ .sType = c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO };
        try check(c.vkCreateSemaphore(dev, &semaphoreInfo, null, &frameData.swapchainSemaphore));
        errdefer c.vkDestroySemaphore(dev, frameData.swapchainSemaphore, null);

        const fenceInfo: c.VkFenceCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
            .flags = c.VK_FENCE_CREATE_SIGNALED_BIT, // so the first wait doesn't block forever
        };
        try check(c.vkCreateFence(dev, &fenceInfo, null, &frameData.renderFence));
        return frameData;
    }

    pub fn clean(self: *FrameData, device: LogicalDevice) void {
        const dev = device.deviceHandler;
        c.vkDestroyFence(dev, self.renderFence, null);
        c.vkDestroySemaphore(dev, self.swapchainSemaphore, null);
        c.vkFreeCommandBuffers(dev, self.commandPool, 1, &self.commandBuffer);
        c.vkDestroyCommandPool(dev, self.commandPool, null);
    }
};
