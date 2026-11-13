const std = @import("std");
const c = @import("c");
const check = @import("vkResult.zig").check;
const LogicalDevice = @import("logicalDevice.zig").LogicalDevice;

fn readSpirv(io: std.Io, alloc: std.mem.Allocator, path: []const u8) ![]align(4) u8 {
    const raw = try std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(16 * 1024 * 1024));
    defer alloc.free(raw);

    if (raw.len < 20 or raw.len % 4 != 0) return error.InvalidSpirv;
    if (std.mem.readInt(u32, raw[0..4], .little) != 0x07230203) return error.InvalidSpirv; // magic number

    const aligned = try alloc.alignedAlloc(u8, .@"4", raw.len);
    @memcpy(aligned, raw);
    return aligned;
}

fn createShaderModule(device: c.VkDevice, code: []align(4) const u8) !c.VkShaderModule {
    const info: c.VkShaderModuleCreateInfo = .{
        .sType = c.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
        .codeSize = code.len, // in BYTES
        .pCode = @ptrCast(code.ptr), // u8 pointer -> u32 pointer; OK because it's align(4)
    };
    var module: c.VkShaderModule = null;
    try check(c.vkCreateShaderModule(device, &info, null, &module));
    return module;
}

pub const StageDesc = struct {
    path: []const u8,
    stage: c.VkShaderStageFlagBits,
    entry: [:0]const u8 = "main", // must outlive pipeline creation (a literal is fine)
};

pub const Shader = struct {
    allocator: std.mem.Allocator,
    modules: []c.VkShaderModule,
    stages: []c.VkPipelineShaderStageCreateInfo,

    pub fn init(
        io: std.Io,
        allocator: std.mem.Allocator,
        device: LogicalDevice,
        descs: []const StageDesc,
    ) !Shader {
        const modules = try allocator.alloc(c.VkShaderModule, descs.len);
        errdefer allocator.free(modules);
        const stages = try allocator.alloc(c.VkPipelineShaderStageCreateInfo, descs.len);
        errdefer allocator.free(stages);

        var created: usize = 0;
        errdefer for (modules[0..created]) |m| c.vkDestroyShaderModule(device.deviceHandler, m, null);

        for (descs, 0..) |d, i| {
            const code = try readSpirv(io, allocator, d.path);
            defer allocator.free(code); // safe: vkCreateShaderModule copies the bytecode

            modules[i] = try createShaderModule(device.deviceHandler, code);
            created += 1;

            stages[i] = .{
                .sType = c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
                .stage = d.stage,
                .module = modules[i],
                .pName = d.entry.ptr,
            };
        }

        return .{ .allocator = allocator, .modules = modules, .stages = stages };
    }

    /// Valid for as long as this Shader is alive.
    pub fn getStages(self: *const Shader) []const c.VkPipelineShaderStageCreateInfo {
        return self.stages;
    }

    /// Call once the pipeline(s) using it have been created.
    pub fn clean(self: *Shader, device: LogicalDevice) void {
        for (self.modules) |m| c.vkDestroyShaderModule(device.deviceHandler, m, null);
        self.allocator.free(self.modules);
        self.allocator.free(self.stages);
    }
};
