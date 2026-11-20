const std = @import("std");
const c = @import("c");
const Scene = @import("scene.zig").Scene;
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

    /// Start of frame. Build your UI with ImGui_* calls after this, before render().
    pub fn beginFrame(self: *Gui) void {
        _ = self;
        c.cImGui_ImplVulkan_NewFrame();
        c.cImGui_ImplWin32_NewFrame();
        c.ImGui_NewFrame();
    }

    pub fn renderEngineWindow(self: *Gui, scene: *Scene) !void {
        _ = c.ImGui_Begin("Engine:", null, 0);
        c.ImGui_Text("Objects: %d", @as(c_int, @intCast(scene.objects.items.len)));
        if (c.ImGui_TreeNode("Objects")) {
            for (scene.objects.items, 0..) |*object, idx| {
                const id = try std.fmt.allocPrint(self.allocator, "{d}", .{idx});
                defer self.allocator.free(id);
                _ = c.ImGui_PushID(id.ptr);
                c.ImGui_Text(id.ptr);
                _ = c.ImGui_DragFloat3Ex("Position", &object.transform.position.x, 0.05, 0, 0, "%.2f", 0);
                _ = c.ImGui_DragFloat3Ex("Rotation", &object.transform.rotation.x, 0.05, 0, 0, "%.2f", 0);
                _ = c.ImGui_DragFloat3Ex("Scale", &object.transform.scale.x, 0.05, 0, 0, "%.2f", 0);
                _ = c.ImGui_PopID();
            }
            c.ImGui_TreePop();
        }
        if (c.ImGui_TreeNode("Camera")) {
            _ = c.ImGui_DragFloat3Ex("Position", &scene.camera.position, 0.05, 0, 0, "%.2f", 0);
            _ = c.ImGui_SliderAngle("Yaw", &scene.camera.yaw);
            _ = c.ImGui_SliderAngleEx("Pitch", &scene.camera.pitch, -89, 89, "%.0f deg", 0);
            c.ImGui_TreePop();
        }
        c.ImGui_End();
    }

    /// Call inside vkCmdBeginRendering / vkCmdEndRendering, after your own draws.
    pub fn render(self: *Gui, cmd: c.VkCommandBuffer) void {
        _ = self;
        c.ImGui_Render();
        c.cImGui_ImplVulkan_RenderDrawData(c.ImGui_GetDrawData(), cmd);
    }

    /// True while ImGui is using the keyboard (e.g. typing in a text field):
    /// the app should ignore key presses then.
    pub fn wantsKeyboard(self: *const Gui) bool {
        if (!self.ready) return false;
        return c.ImGui_GetIO().*.WantCaptureKeyboard;
    }

    /// True while the mouse is over an ImGui window or dragging one of its widgets:
    /// the app should ignore mouse clicks then.
    pub fn wantsMouse(self: *const Gui) bool {
        if (!self.ready) return false;
        return c.ImGui_GetIO().*.WantCaptureMouse;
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
