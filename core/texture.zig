const std = @import("std");
const c = @import("c");
const Buffer = @import("buffer.zig").Buffer;
const check = @import("vkResult.zig").check;
const transitionImage = @import("vkUtil.zig").transitionImage;

/// What a Texture needs to upload itself, so this file doesn't import renderer.zig.
pub const UploadContext = struct {
    device: c.VkDevice,
    vma: c.VmaAllocator,
    queue: c.VkQueue,
    pool: c.VkCommandPool, // from the graphics queue family; TRANSIENT is a good flag
};

pub const Texture = struct {
    image: c.VkImage,
    alloc: c.VmaAllocation,
    view: c.VkImageView,

    // sRGB for color/albedo textures: the GPU decodes to linear when sampling.
    // Use R8G8B8A8_UNORM for data textures (normal maps, roughness, ...).
    pub const format: c.VkFormat = c.VK_FORMAT_R8G8B8A8_SRGB;

    /// `pixels` is tightly packed RGBA8, width * height * 4 bytes.
    pub fn init(ctx: UploadContext, pixels: []const u8, width: u32, height: u32) !Texture {
        return create(ctx, pixels, width, height, 1);
    }

    /// A cubemap. `pixels` is six square RGBA8 faces back to back: +X, -X, +Y, -Y, +Z, -Z.
    pub fn initCube(ctx: UploadContext, pixels: []const u8, size: u32) !Texture {
        return create(ctx, pixels, size, size, 6);
    }

    /// layers: 1 for a normal texture, 6 for a cubemap
    fn create(ctx: UploadContext, pixels: []const u8, width: u32, height: u32, layers: u32) !Texture {
        std.debug.assert(pixels.len == @as(usize, width) * height * 4 * layers);
        const isCube = layers == 6;

        // Staging buffer: Buffer.init creates host-visible, mapped memory the CPU can fill
        var staging = try Buffer.init(ctx.vma, pixels, c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
        defer staging.clean(ctx.vma); // runs after the queue is idle, below

        var tex: Texture = undefined;
        tex.view = null;

        const imageInfo: c.VkImageCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
            .flags = if (isCube) c.VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT else 0,
            .imageType = c.VK_IMAGE_TYPE_2D,
            .format = format,
            .extent = .{ .width = width, .height = height, .depth = 1 },
            .mipLevels = 1,
            .arrayLayers = layers,
            .samples = c.VK_SAMPLE_COUNT_1_BIT,
            .tiling = c.VK_IMAGE_TILING_OPTIMAL,
            .usage = c.VK_IMAGE_USAGE_TRANSFER_DST_BIT | c.VK_IMAGE_USAGE_SAMPLED_BIT,
            .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
        };
        const allocInfo: c.VmaAllocationCreateInfo = .{ .usage = c.VMA_MEMORY_USAGE_AUTO };
        try check(c.vmaCreateImage(ctx.vma, &imageInfo, &allocInfo, &tex.image, &tex.alloc, null));
        errdefer c.vmaDestroyImage(ctx.vma, tex.image, tex.alloc);

        // ---- one-shot command buffer: record, submit once, wait, free ----
        const allocateInfo: c.VkCommandBufferAllocateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            .commandPool = ctx.pool,
            .level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
            .commandBufferCount = 1,
        };
        var cmd: c.VkCommandBuffer = null;
        try check(c.vkAllocateCommandBuffers(ctx.device, &allocateInfo, &cmd));
        defer c.vkFreeCommandBuffers(ctx.device, ctx.pool, 1, &cmd);

        const beginInfo: c.VkCommandBufferBeginInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
        };
        try check(c.vkBeginCommandBuffer(cmd, &beginInfo));

        // UNDEFINED -> TRANSFER_DST
        transitionImage(
            cmd,
            tex.image,
            c.VK_IMAGE_LAYOUT_UNDEFINED,
            c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
            c.VK_PIPELINE_STAGE_2_NONE,
            0,
            c.VK_PIPELINE_STAGE_2_COPY_BIT,
            c.VK_ACCESS_2_TRANSFER_WRITE_BIT,
            c.VK_IMAGE_ASPECT_COLOR_BIT,
        );

        const region: c.VkBufferImageCopy = .{
            .bufferOffset = 0,
            .bufferRowLength = 0, // 0 = tightly packed
            .bufferImageHeight = 0,
            .imageSubresource = .{
                .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
                .mipLevel = 0,
                .baseArrayLayer = 0,
                .layerCount = layers,
            },
            .imageOffset = .{ .x = 0, .y = 0, .z = 0 },
            .imageExtent = .{ .width = width, .height = height, .depth = 1 },
        };
        c.vkCmdCopyBufferToImage(cmd, staging.handle, tex.image, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &region);

        // TRANSFER_DST -> SHADER_READ_ONLY
        transitionImage(
            cmd,
            tex.image,
            c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
            c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
            c.VK_PIPELINE_STAGE_2_COPY_BIT,
            c.VK_ACCESS_2_TRANSFER_WRITE_BIT,
            c.VK_PIPELINE_STAGE_2_FRAGMENT_SHADER_BIT,
            c.VK_ACCESS_2_SHADER_SAMPLED_READ_BIT,
            c.VK_IMAGE_ASPECT_COLOR_BIT,
        );

        try check(c.vkEndCommandBuffer(cmd));

        const cmdInfo: c.VkCommandBufferSubmitInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO,
            .commandBuffer = cmd,
        };
        const submit: c.VkSubmitInfo2 = .{
            .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO_2,
            .commandBufferInfoCount = 1,
            .pCommandBufferInfos = &cmdInfo,
        };
        try check(c.vkQueueSubmit2(ctx.queue, 1, &submit, null));
        try check(c.vkQueueWaitIdle(ctx.queue)); // simple and fine at load time

        const viewInfo: c.VkImageViewCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
            .image = tex.image,
            .viewType = if (isCube) c.VK_IMAGE_VIEW_TYPE_CUBE else c.VK_IMAGE_VIEW_TYPE_2D,
            .format = format,
            .subresourceRange = .{
                .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
                .baseMipLevel = 0,
                .levelCount = 1,
                .baseArrayLayer = 0,
                .layerCount = layers,
            },
        };
        try check(c.vkCreateImageView(ctx.device, &viewInfo, null, &tex.view));

        return tex;
    }

    pub fn clean(self: *Texture, device: c.VkDevice, vma: c.VmaAllocator) void {
        c.vkDestroyImageView(device, self.view, null);
        c.vmaDestroyImage(vma, self.image, self.alloc);
    }
};
