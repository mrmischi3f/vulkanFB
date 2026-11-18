const std = @import("std");
const c = @import("c");
const check = @import("vkResult.zig").check;

pub const Buffer = struct {
    handle: c.VkBuffer,
    alloc: c.VmaAllocation,

    // Host-visible, persistently mapped buffer filled once. Fine for small meshes;
    // a staging upload to device-local memory replaces this once there are real meshes.
    pub fn init(vma: c.VmaAllocator, data: []const u8, usage: c.VkBufferUsageFlags) !Buffer {
        const bufInfo: c.VkBufferCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
            .size = data.len,
            .usage = usage,
            .sharingMode = c.VK_SHARING_MODE_EXCLUSIVE,
        };
        const allocInfo: c.VmaAllocationCreateInfo = .{
            .usage = c.VMA_MEMORY_USAGE_AUTO,
            .flags = c.VMA_ALLOCATION_CREATE_HOST_ACCESS_SEQUENTIAL_WRITE_BIT |
                c.VMA_ALLOCATION_CREATE_MAPPED_BIT,
        };
        var buf: Buffer = undefined;
        var info: c.VmaAllocationInfo = undefined;
        try check(c.vmaCreateBuffer(vma, &bufInfo, &allocInfo, &buf.handle, &buf.alloc, &info));
        @memcpy(@as([*]u8, @ptrCast(info.pMappedData))[0..data.len], data);
        return buf;
    }

    pub fn clean(self: *Buffer, vma: c.VmaAllocator) void {
        c.vmaDestroyBuffer(vma, self.handle, self.alloc);
    }
};
