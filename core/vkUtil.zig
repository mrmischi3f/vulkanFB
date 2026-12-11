const c = @import("c");

pub fn transitionImage(
    cmd: c.VkCommandBuffer,
    image: c.VkImage,
    oldLayout: c.VkImageLayout,
    newLayout: c.VkImageLayout,
    srcStage: c.VkPipelineStageFlags2,
    srcAccess: c.VkAccessFlags2,
    dstStage: c.VkPipelineStageFlags2,
    dstAccess: c.VkAccessFlags2,
    aspect: c.VkImageAspectFlags,
) void {
    const barrier: c.VkImageMemoryBarrier2 = .{
        .sType = c.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2,
        .srcStageMask = srcStage,
        .srcAccessMask = srcAccess,
        .dstStageMask = dstStage,
        .dstAccessMask = dstAccess,
        .oldLayout = oldLayout,
        .newLayout = newLayout,
        .srcQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex = c.VK_QUEUE_FAMILY_IGNORED,
        .image = image,
        .subresourceRange = .{
            .aspectMask = aspect,
            .baseMipLevel = 0,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = c.VK_REMAINING_ARRAY_LAYERS, // 1, or all 6 faces of a cubemap
        },
    };
    const dependencyInfo: c.VkDependencyInfo = .{
        .sType = c.VK_STRUCTURE_TYPE_DEPENDENCY_INFO,
        .imageMemoryBarrierCount = 1,
        .pImageMemoryBarriers = &barrier,
    };
    c.vkCmdPipelineBarrier2(cmd, &dependencyInfo);
}
