const std = @import("std");
const c = @import("c");
const check = @import("vkResult.zig").check;
const LogicalDevice = @import("logicalDevice.zig").LogicalDevice;

// The Vulkan backend keeps a pointer to this and reads it later (it builds its pipeline lazily),
// so it needs a fixed address. A file-level variable never moves, whatever happens to the Gui struct.
var g_colorFormat: c.VkFormat = c.VK_FORMAT_UNDEFINED;
var g_depthFormat: c.VkFormat = c.VK_FORMAT_UNDEFINED;

pub const GuiInit = struct {
    hwnd: ?*anyopaque,
    instance: c.VkInstance,
    physicalDevice: c.VkPhysicalDevice,
    device: LogicalDevice,
    imageCount: u32,
    colorFormat: c.VkFormat,
    depthFormat: c.VkFormat,
    allocator: std.mem.Allocator,
};

/// The Vulkan + Win32 backend of ImGui, owned by the Renderer. Building the
/// windows themselves happens in DebugUi (Engine side).
pub const Gui = struct {
    pool: c.VkDescriptorPool = null,
    device: c.VkDevice = null,
    ready: bool = false,
    allocator: std.mem.Allocator = undefined,

    pub fn init(self: *Gui, d: GuiInit) !void {
        g_colorFormat = d.colorFormat;
        g_depthFormat = d.depthFormat;
        self.device = d.device.deviceHandler;
        self.allocator = d.allocator;

        const poolSizes = [_]c.VkDescriptorPoolSize{
            .{ .type = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .descriptorCount = 100 },
            .{ .type = c.VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, .descriptorCount = 100 },
            .{ .type = c.VK_DESCRIPTOR_TYPE_SAMPLER, .descriptorCount = 100 },
            .{ .type = c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, .descriptorCount = 100 },
        };
        const poolInfo: c.VkDescriptorPoolCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
            .flags = c.VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT,
            .maxSets = 300,
            .poolSizeCount = poolSizes.len,
            .pPoolSizes = &poolSizes,
        };
        try check(c.vkCreateDescriptorPool(self.device, &poolInfo, null, &self.pool));
        errdefer c.vkDestroyDescriptorPool(self.device, self.pool, null);

        _ = c.ImGui_CreateContext(null);
        if (!c.cImGui_ImplWin32_Init(d.hwnd)) return error.ImGuiWin32InitFailed;

        var rendering = std.mem.zeroes(c.VkPipelineRenderingCreateInfoKHR);
        rendering.sType = c.VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO_KHR;
        rendering.colorAttachmentCount = 1;
        rendering.pColorAttachmentFormats = &g_colorFormat;
        rendering.depthAttachmentFormat = g_depthFormat;

        var info = std.mem.zeroes(c.ImGui_ImplVulkan_InitInfo);
        info.ApiVersion = c.VK_API_VERSION_1_3;
        info.Instance = d.instance;
        info.PhysicalDevice = d.physicalDevice;
        info.Device = d.device.deviceHandler;
        info.QueueFamily = d.device.queueFamilyIndex;
        info.Queue = d.device.deviceQueue;
        info.DescriptorPool = self.pool;
        info.MinImageCount = d.imageCount;
        info.ImageCount = d.imageCount;
        info.UseDynamicRendering = true;
        info.PipelineInfoMain.PipelineRenderingCreateInfo = rendering; // older ImGui: info.PipelineRenderingCreateInfo
        if (!c.cImGui_ImplVulkan_Init(&info)) return error.ImGuiVulkanInitFailed;

        self.ready = true;
    }

    /// Start of frame. Build your UI with ImGui_* calls after this, then render() or endFrame().
    pub fn beginFrame(self: *Gui) void {
        _ = self;
        c.cImGui_ImplVulkan_NewFrame();
        c.cImGui_ImplWin32_NewFrame();
        c.ImGui_NewFrame();
    }

    /// Call inside vkCmdBeginRendering / vkCmdEndRendering, after your own draws.
    pub fn render(self: *Gui, cmd: c.VkCommandBuffer) void {
        _ = self;
        c.ImGui_Render();
        c.cImGui_ImplVulkan_RenderDrawData(c.ImGui_GetDrawData(), cmd);
    }

    /// Ends a frame that won't be drawn (skipped frame). Every beginFrame() needs
    /// render() or endFrame() before the next one.
    pub fn endFrame(self: *Gui) void {
        _ = self;
        c.ImGui_EndFrame();
    }

    /// Call after vkDeviceWaitIdle, before destroying the device.
    pub fn deinit(self: *Gui) void {
        if (!self.ready) return;
        c.cImGui_ImplVulkan_Shutdown();
        c.cImGui_ImplWin32_Shutdown();
        c.ImGui_DestroyContext(null);
        c.vkDestroyDescriptorPool(self.device, self.pool, null);
        self.ready = false;
    }
};
