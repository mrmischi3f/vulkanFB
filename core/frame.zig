const std = @import("std");
const LogicalDevice = @import("logicalDevice.zig").LogicalDevice;
const c = @import("c");
const check = @import("vkResult.zig").check;

pub const FrameData = struct {
    commandPool: c.VkCommandPool,
    commandBuffer: c.VkCommandBuffer,
    swapchainSemaphore: c.VkSemaphore,
    renderFence: c.VkFence,

    pub fn init(device: LogicalDevice) !FrameData {
        const commandPoolInfo: c.VkCommandPoolCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
            .flags = c.VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
            .queueFamilyIndex = device.queueFamilyIndex,
        };

        var frameData = std.mem.zeroes(FrameData);
        // Create command Pool
        try check(c.vkCreateCommandPool(device.deviceHandler, &commandPoolInfo, null, &frameData.commandPool));

        const commandBufferAllocateInfo: c.VkCommandBufferAllocateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            .commandPool = frameData.commandPool,
            .commandBufferCount = 1,
            .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
        };
        // Allocate Command Buffer
        try check(c.vkAllocateCommandBuffers(device.deviceHandler, &commandBufferAllocateInfo, &frameData.commandBuffer));
        const semaphoreInfo: c.VkSemaphoreCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO,
        };

        try check(c.vkCreateSemaphore(device.deviceHandler, &semaphoreInfo, null, &frameData.swapchainSemaphore));

        const fenceInfo: c.VkFenceCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
            .flags = c.VK_FENCE_CREATE_SIGNALED_BIT, // so the first wait doesn't block forever
        };
        try check(c.vkCreateFence(device.deviceHandler, &fenceInfo, null, &frameData.renderFence));
        return frameData;
    }

    pub fn clear(self: *FrameData, device: LogicalDevice) void {
        // TODO destroy fences and stuff??
        c.vkDestroyFence(device.deviceHandler, self.renderFence, null);
        c.vkDestroySemaphore(device.deviceHandler, self.swapchainSemaphore, null);
        c.vkFreeCommandBuffers(device.deviceHandler, self.commandPool, 1, &self.commandBuffer);
        c.vkDestroyCommandPool(device.deviceHandler, self.commandPool, null);
    }
};
