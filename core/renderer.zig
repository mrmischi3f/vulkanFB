const std = @import("std");
const builtin = @import("builtin");
const Window = @import("../window.zig").Window;
const c = @import("c");
const vkResult = @import("vkResult.zig");
const PhysicalDevices = @import("physicalDevice.zig").PhysicalDevices;
const PhysicalDevice = @import("physicalDevice.zig").PhysicalDevice;
const LogicalDevice = @import("logicalDevice.zig").LogicalDevice;
const FrameData = @import("frame.zig").FrameData;
const Shader = @import("shader.zig").Shader;
const Pipeline = @import("pipeline.zig").Pipeline;
const Gui = @import("debug.zig").Gui;
const matrix = @import("../math/matrix.zig");
const Buffer = @import("buffer.zig").Buffer;
const scene_ = @import("scene.zig");
const Scene = scene_.Scene;
const UploadContext = @import("texture.zig").UploadContext;
const Texture = @import("texture.zig").Texture;
const GpuTimer = @import("gpuTimer.zig").GpuTimer;
const DescriptorAllocator = @import("descriptorAllocator.zig").DescriptorAllocator;
const PoolRatio = @import("descriptorAllocator.zig").PoolRatio;
const check = vkResult.check;
const transitionImage = @import("vkUtil.zig").transitionImage;

// Validation layers are only enabled in Debug builds.
const enableValidationLayers = builtin.mode == .debug;
const validationLayers = [_][*:0]const u8{
    "VK_LAYER_KHRONOS_validation",
};

// One depth format shared by the depth image, the main pipeline and ImGui's pipeline.
pub const depth_format: c.VkFormat = c.VK_FORMAT_D32_SFLOAT;

/// GPU copy of one object's mesh and texture. gpuMeshes[i] belongs to scene.objects[i].
const GpuMesh = struct {
    vertexBuffer: Buffer,
    indexBuffer: Buffer,
    indexCount: u32,
    materialUbo: Buffer,
    material: scene_.Material,
    texture: ?Texture, // null: the descriptor set points at the renderer's white texture
    descriptorSet: c.VkDescriptorSet, // freed with the descriptor pool
};

fn checkValidationLayerSupport(allocator: std.mem.Allocator) !bool {
    var layerCount: u32 = 0;
    try check(c.vkEnumerateInstanceLayerProperties(&layerCount, null));
    const availableLayers = try allocator.alloc(c.VkLayerProperties, layerCount);
    defer allocator.free(availableLayers);
    try check(c.vkEnumerateInstanceLayerProperties(&layerCount, availableLayers.ptr));

    for (validationLayers) |layerName| {
        const found = for (availableLayers[0..layerCount]) |*layer| {
            if (std.mem.eql(u8, std.mem.span(layerName), std.mem.sliceTo(&layer.layerName, 0))) break true;
        } else false;

        if (!found) {
            std.debug.print("[-] Validation layer {s} not available\n", .{layerName});
            return false;
        }
    }
    return true;
}

fn debugCallback(
    severity: c.VkDebugUtilsMessageSeverityFlagBitsEXT,
    messageType: c.VkDebugUtilsMessageTypeFlagsEXT,
    pCallbackData: [*c]const c.VkDebugUtilsMessengerCallbackDataEXT,
    pUserData: ?*anyopaque,
) callconv(.c) c.VkBool32 {
    _ = messageType;
    _ = pUserData;
    const level = if (severity >= c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT)
        "ERROR"
    else if (severity >= c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT)
        "WARNING"
    else
        "INFO";
    std.debug.print("[validation {s}] {s}\n", .{ level, std.mem.span(pCallbackData.*.pMessage) });
    return c.VK_FALSE; // VK_FALSE: don't abort the call that triggered the message
}

fn debugMessengerCreateInfo() c.VkDebugUtilsMessengerCreateInfoEXT {
    return .{
        .sType = c.VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
        .messageSeverity = c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT,
        .messageType = c.VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT |
            c.VK_DEBUG_UTILS_MESSAGE_TYPE_PERFORMANCE_BIT_EXT,
        .pfnUserCallback = debugCallback,
    };
}

const Frame = struct {
    cmd: c.VkCommandBuffer,
    imageIndex: u32,
    slot: *FrameData,
    target: RenderTarget,
};

const RenderTarget = struct {
    colorImage: c.VkImage,
    colorView: c.VkImageView,
    depthImage: c.VkImage,
    depthView: c.VkImageView,
    extent: c.VkExtent2D,
};

const VulkanContext = struct {
    appInfo: c.VkApplicationInfo,
    instance: c.VkInstance,
    surface: c.VkSurfaceKHR,
    surfaceCapabilities: c.VkSurfaceCapabilitiesKHR,
    debugMessenger: c.VkDebugUtilsMessengerEXT,
    physicalDevice: PhysicalDevice,
    logicalDevice: LogicalDevice,
    vmaAlloc: c.VmaAllocator,
    swapchain: c.VkSwapchainKHR,
    swapchainImages: []c.VkImage,
    swapchainImageViews: []c.VkImageView,
    depthImage: c.VkImage,
    depthAlloc: c.VmaAllocation,
    depthView: c.VkImageView,
    frames: []FrameData,
    renderSemaphores: []c.VkSemaphore,
    sampler: c.VkSampler,
    descriptorSetLayout: c.VkDescriptorSetLayout,
    textureCommandPool: c.VkCommandPool,
};

// Each object's descriptor set holds one combined image sampler (its texture)
const objectSetRatios = [_]PoolRatio{
    .{ .type = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .perSet = 1 },
    .{ .type = c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, .perSet = 1 },
};

/// Everything Vulkan: device, swapchain, frames, pipeline, ImGui and the GPU copies
/// of the scene's meshes. Draws whatever Scene it is given.
pub const Renderer = struct {
    allocator: std.mem.Allocator,
    io: std.Io,
    context: VulkanContext,
    window: ?*Window,
    frameFlightCount: usize = 2,
    frameNumber: usize = 0,
    mainShader: ?Shader,
    mainPipeline: ?Pipeline,
    gpuMeshes: std.ArrayList(GpuMesh) = .empty,
    // 1x1 white, for objects without a texture, so every draw uses the same pipeline
    defaultTexture: ?Texture = null,
    descriptorAllocator: DescriptorAllocator,
    gpuTimer: GpuTimer = .{},
    gui: Gui = .{},

    pub fn create(alloc: std.mem.Allocator, io: std.Io, window: *Window) Renderer {
        std.debug.print("ImGui: {s}\n", .{c.ImGui_GetVersion()});
        return .{
            .allocator = alloc,
            .io = io,
            .window = window,
            .context = .{
                .appInfo = .{}, // zero-initialized: not optional, so it can't be null
                .instance = null,
                .surface = null,
                .surfaceCapabilities = std.mem.zeroes(c.VkSurfaceCapabilitiesKHR),
                .debugMessenger = null,
                .physicalDevice = undefined, // set by selectPhysicalDevice() in initialize()
                .logicalDevice = std.mem.zeroes(LogicalDevice),
                .vmaAlloc = null,
                .swapchain = null,
                .swapchainImages = &.{},
                .swapchainImageViews = &.{},
                .depthImage = null,
                .depthAlloc = null,
                .depthView = null,
                .frames = &.{},
                .renderSemaphores = &.{},
                .sampler = null,
                .descriptorSetLayout = null,
                .textureCommandPool = null,
            },
            .mainShader = null,
            .mainPipeline = null,
            .descriptorAllocator = .{ .allocator = alloc, .ratios = &objectSetRatios },
        };
    }

    pub fn initialize(self: *Renderer) !void {
        var extensionCount: u32 = 0;
        try check(c.vkEnumerateInstanceExtensionProperties(null, &extensionCount, null));
        std.debug.print("[+] Vulkan supports {d} extensions\n", .{extensionCount});
        try self.createVulkanInstance();
        try self.createVulkanSurface();
        try self.setupDebugMessenger();
        try self.selectPhysicalDevice();
        try self.createLogicalDevice();
        try self.createVMA();
        try self.createSwapchain();
        try self.createSwapchainImagesViews();
        try self.createDepth();
        try self.createFrames();
        try self.createTextureContext();
        self.gpuTimer = try GpuTimer.init(
            self.context.logicalDevice.deviceHandler,
            self.context.physicalDevice.deviceHandler,
            self.context.physicalDevice.deviceProperties,
            self.context.logicalDevice.queueFamilyIndex,
            @intCast(self.frameFlightCount),
        );

        try self.setupImgui();

        try self.createMainShader("zig-out/shaders/vertex.spv", "zig-out/shaders/fragment.spv");
        try self.createPipeline();

        // The WM_SIZE sent while the window was being created is already satisfied
        self.window.?.clearResized();
    }

    /// Starts the ImGui frame. Build the UI after this, then call drawFrame().
    pub fn beginUi(self: *Renderer) void {
        self.gui.beginFrame();
    }

    /// Draws the scene and the UI built since beginUi().
    pub fn drawFrame(self: *Renderer, scene: *const Scene) !void {
        const win = &self.window.?;

        // beginUi() already started an ImGui frame. If this frame isn't drawn
        // (minimized, swapchain out of date, an error) it must still be ended.
        var uiRendered = false;
        defer if (!uiRendered) self.gui.endFrame();

        // Minimized: skip the whole frame before touching fences or acquiring
        if (win.*.isMinimized()) return;

        // Upload meshes added to the scene since the last frame
        try self.syncMeshes(scene);
        try self.syncMaterials(scene);

        const slot: u32 = @intCast(self.frameNumber % self.frameFlightCount);
        const frame = &self.context.frames[slot];
        const device = self.context.logicalDevice.deviceHandler;
        const queue = self.context.logicalDevice.deviceQueue;
        const timeout = std.math.maxInt(u64);

        // 1. Wait until the GPU is done with this frame slot (do NOT reset yet)
        try check(c.vkWaitForFences(device, 1, &frame.renderFence, c.VK_TRUE, timeout));
        // This slot's previous frame is finished, so its GPU timestamps are ready
        self.gpuTimer.collect(device, slot);

        // 2. Acquire. Handled by hand: OUT_OF_DATE returns early (nothing was acquired
        //    or signaled). SUBOPTIMAL is a success code and must keep rendering.
        var imageIndex: u32 = 0;
        const acquire = c.vkAcquireNextImageKHR(device, self.context.swapchain, timeout, frame.swapchainSemaphore, null, &imageIndex);
        if (acquire == c.VK_ERROR_OUT_OF_DATE_KHR) {
            try self.recreateSwapchain();
            return;
        }
        if (acquire != c.VK_SUCCESS and acquire != c.VK_SUBOPTIMAL_KHR) return error.AcquireFailed;

        // 3. We are definitely going to submit now, so re-arm the fence
        try check(c.vkResetFences(device, 1, &frame.renderFence));

        const image = self.context.swapchainImages[imageIndex];
        const renderSemaphore = &self.context.renderSemaphores[imageIndex];
        const extent = self.context.surfaceCapabilities.currentExtent;

        // 5. Record the command buffer
        const cmd = frame.commandBuffer;
        try check(c.vkResetCommandPool(device, frame.commandPool, 0));
        const beginInfo: c.VkCommandBufferBeginInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
        };
        try check(c.vkBeginCommandBuffer(cmd, &beginInfo));
        self.gpuTimer.begin(cmd, slot);

        // Color: UNDEFINED -> COLOR_ATTACHMENT_OPTIMAL
        transitionImage(
            cmd,
            image,
            c.VK_IMAGE_LAYOUT_UNDEFINED,
            c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
            c.VK_PIPELINE_STAGE_2_COLOR_ATTACHMENT_OUTPUT_BIT,
            0,
            c.VK_PIPELINE_STAGE_2_COLOR_ATTACHMENT_OUTPUT_BIT,
            c.VK_ACCESS_2_COLOR_ATTACHMENT_WRITE_BIT,
            c.VK_IMAGE_ASPECT_COLOR_BIT,
        );

        // Depth: UNDEFINED -> DEPTH_ATTACHMENT_OPTIMAL.
        // The non-zero src stage/access also makes this frame wait for the previous
        // frame's depth writes, since one depth image is shared by both frames in flight.
        const depthStages: c.VkPipelineStageFlags2 = c.VK_PIPELINE_STAGE_2_EARLY_FRAGMENT_TESTS_BIT |
            c.VK_PIPELINE_STAGE_2_LATE_FRAGMENT_TESTS_BIT;
        transitionImage(
            cmd,
            self.context.depthImage,
            c.VK_IMAGE_LAYOUT_UNDEFINED,
            c.VK_IMAGE_LAYOUT_DEPTH_ATTACHMENT_OPTIMAL,
            depthStages,
            c.VK_ACCESS_2_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT,
            depthStages,
            c.VK_ACCESS_2_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT | c.VK_ACCESS_2_DEPTH_STENCIL_ATTACHMENT_READ_BIT,
            c.VK_IMAGE_ASPECT_DEPTH_BIT,
        );

        const colorAttachment: c.VkRenderingAttachmentInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO,
            .imageView = self.context.swapchainImageViews[imageIndex],
            .imageLayout = c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
            .loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR,
            .storeOp = c.VK_ATTACHMENT_STORE_OP_STORE,
            // Dark slate #1E2A3A, given in linear values: the sRGB swapchain converts on write
            .clearValue = .{ .color = .{ .float32 = .{ 0.013, 0.023, 0.042, 1.0 } } },
        };

        const depthAttachment: c.VkRenderingAttachmentInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO,
            .imageView = self.context.depthView,
            .imageLayout = c.VK_IMAGE_LAYOUT_DEPTH_ATTACHMENT_OPTIMAL,
            .loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR,
            .storeOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
            .clearValue = .{ .depthStencil = .{ .depth = 1.0, .stencil = 0 } },
        };

        const renderingInfo: c.VkRenderingInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_RENDERING_INFO,
            .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = extent },
            .layerCount = 1,
            .colorAttachmentCount = 1,
            .pColorAttachments = &colorAttachment,
            .pDepthAttachment = &depthAttachment,
        };
        c.vkCmdBeginRendering(cmd, &renderingInfo);

        c.vkCmdBindPipeline(cmd, c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.mainPipeline.?.pipelineHandle);

        // Viewport and scissor are dynamic state: they must be set once per command buffer
        const viewport: c.VkViewport = .{
            .x = 0,
            .y = 0,
            .width = @floatFromInt(extent.width),
            .height = @floatFromInt(extent.height),
            .minDepth = 0,
            .maxDepth = 1,
        };
        c.vkCmdSetViewport(cmd, 0, 1, &viewport);
        const scissor: c.VkRect2D = .{ .offset = .{ .x = 0, .y = 0 }, .extent = extent };
        c.vkCmdSetScissor(cmd, 0, 1, &scissor);

        // Scene: one draw per object. Layout of the push constants: see Pipeline.
        const layout = self.mainPipeline.?.layout;
        const aspect = @as(f32, @floatFromInt(extent.width)) / @as(f32, @floatFromInt(extent.height));
        const proj = matrix.perspective(scene.camera.fovY, aspect, scene.camera.near, scene.camera.far);
        const viewProj = matrix.mul(proj, scene.camera.viewMatrix());

        // Same for every object: pushed once, they stay set for all the draws below
        c.vkCmdPushConstants(cmd, layout, c.VK_SHADER_STAGE_VERTEX_BIT, Pipeline.viewProjOffset, @sizeOf(matrix.Mat4), &viewProj);
        // Specular needs the camera position: copy it in rather than storing it in two places
        var lighting = scene.lighting;
        lighting.viewPos = scene.camera.position;
        c.vkCmdPushConstants(cmd, layout, c.VK_SHADER_STAGE_FRAGMENT_BIT, Pipeline.lightingOffset, @sizeOf(scene_.Lighting), &lighting);

        for (scene.objects.items, self.gpuMeshes.items) |object, *mesh| {
            const model = object.transform.toMatrix();
            c.vkCmdPushConstants(cmd, layout, c.VK_SHADER_STAGE_VERTEX_BIT, Pipeline.modelOffset, @sizeOf(matrix.Mat4), &model);
            const unlit: u32 = @intFromBool(object.unlit);
            c.vkCmdPushConstants(cmd, layout, c.VK_SHADER_STAGE_FRAGMENT_BIT, Pipeline.unlitOffset, @sizeOf(u32), &unlit);
            c.vkCmdBindDescriptorSets(cmd, c.VK_PIPELINE_BIND_POINT_GRAPHICS, layout, 0, 1, &mesh.descriptorSet, 0, null);

            const offset: c.VkDeviceSize = 0;
            c.vkCmdBindVertexBuffers(cmd, 0, 1, &mesh.vertexBuffer.handle, &offset);
            c.vkCmdBindIndexBuffer(cmd, mesh.indexBuffer.handle, 0, c.VK_INDEX_TYPE_UINT32);
            c.vkCmdDrawIndexed(cmd, mesh.indexCount, 1, 0, 0, 0);
        }

        // ImGui draws on top, still inside the rendering scope
        self.gui.render(cmd);
        uiRendered = true;

        c.vkCmdEndRendering(cmd);

        // COLOR_ATTACHMENT_OPTIMAL -> PRESENT_SRC_KHR
        transitionImage(
            cmd,
            image,
            c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
            c.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
            c.VK_PIPELINE_STAGE_2_COLOR_ATTACHMENT_OUTPUT_BIT,
            c.VK_ACCESS_2_COLOR_ATTACHMENT_WRITE_BIT,
            c.VK_PIPELINE_STAGE_2_BOTTOM_OF_PIPE_BIT,
            0,
            c.VK_IMAGE_ASPECT_COLOR_BIT,
        );

        self.gpuTimer.end(cmd, slot);
        try check(c.vkEndCommandBuffer(cmd));

        // 6. Submit: wait for the acquired image, signal render-finished + fence
        const cmdInfo: c.VkCommandBufferSubmitInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_SUBMIT_INFO,
            .commandBuffer = cmd,
        };
        const waitInfo: c.VkSemaphoreSubmitInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO,
            .semaphore = frame.swapchainSemaphore,
            .stageMask = c.VK_PIPELINE_STAGE_2_COLOR_ATTACHMENT_OUTPUT_BIT,
        };
        const signalInfo: c.VkSemaphoreSubmitInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO,
            .semaphore = renderSemaphore.*,
            .stageMask = c.VK_PIPELINE_STAGE_2_ALL_GRAPHICS_BIT,
        };
        const submitInfo: c.VkSubmitInfo2 = .{
            .sType = c.VK_STRUCTURE_TYPE_SUBMIT_INFO_2,
            .waitSemaphoreInfoCount = 1,
            .pWaitSemaphoreInfos = &waitInfo,
            .commandBufferInfoCount = 1,
            .pCommandBufferInfos = &cmdInfo,
            .signalSemaphoreInfoCount = 1,
            .pSignalSemaphoreInfos = &signalInfo,
        };
        try check(c.vkQueueSubmit2(queue, 1, &submitInfo, frame.renderFence));

        // 7. Present. Also handled by hand so stale swapchains trigger a recreate.
        const presentInfo: c.VkPresentInfoKHR = .{
            .sType = c.VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,
            .waitSemaphoreCount = 1,
            .pWaitSemaphores = renderSemaphore,
            .swapchainCount = 1,
            .pSwapchains = &self.context.swapchain,
            .pImageIndices = &imageIndex,
        };
        const present = c.vkQueuePresentKHR(queue, &presentInfo);

        self.frameNumber += 1;

        // 8. Recreate AFTER present, never between acquire and submit
        if (present == c.VK_ERROR_OUT_OF_DATE_KHR or
            present == c.VK_SUBOPTIMAL_KHR or
            win.*.wasResized())
        {
            try self.recreateSwapchain();
        } else if (present != c.VK_SUCCESS) {
            return error.PresentFailed;
        }
    }

    pub fn clean(self: *Renderer) void {
        _ = c.vkDeviceWaitIdle(self.context.logicalDevice.deviceHandler);

        self.gui.deinit();

        for (self.context.frames) |*frame| {
            frame.clear(self.context.logicalDevice);
        }
        self.allocator.free(self.context.frames);

        self.mainShader.?.clean(self.context.logicalDevice);
        self.mainPipeline.?.clean(self.context.logicalDevice.deviceHandler);

        // Semaphores, image views, depth image, swapchain and their slices
        self.destroySwapchain();

        //Destroying the context used for texture sampling
        const dev = self.context.logicalDevice.deviceHandler;
        c.vkDestroyCommandPool(dev, self.context.textureCommandPool, null);
        self.descriptorAllocator.deinit();
        self.gpuTimer.deinit(dev);
        c.vkDestroyDescriptorSetLayout(dev, self.context.descriptorSetLayout, null);
        c.vkDestroySampler(dev, self.context.sampler, null);

        // Everything allocated through VMA must be freed before the allocator goes
        for (self.gpuMeshes.items) |*mesh| {
            mesh.vertexBuffer.clean(self.context.vmaAlloc);
            mesh.indexBuffer.clean(self.context.vmaAlloc);
            mesh.materialUbo.clean(self.context.vmaAlloc);
            if (mesh.texture) |*texture| texture.clean(dev, self.context.vmaAlloc);
        }
        self.gpuMeshes.deinit(self.allocator);
        if (self.defaultTexture) |*texture| texture.clean(dev, self.context.vmaAlloc);
        c.vmaDestroyAllocator(self.context.vmaAlloc);

        c.vkDestroyDevice(self.context.logicalDevice.deviceHandler, null);
        c.vkDestroySurfaceKHR(self.context.instance, self.context.surface, null);

        // Destroy the messenger last so teardown errors are still reported
        if (enableValidationLayers) {
            // Extension function: not exported by vulkan-1.lib, loaded at runtime.
            const destroyDebugUtilsMessenger: c.PFN_vkDestroyDebugUtilsMessengerEXT =
                @ptrCast(c.vkGetInstanceProcAddr(self.context.instance, "vkDestroyDebugUtilsMessengerEXT"));
            if (destroyDebugUtilsMessenger) |destroy| destroy(self.context.instance, self.context.debugMessenger, null);
        }
        c.vkDestroyInstance(self.context.instance, null);
    }

    fn setupDebugMessenger(self: *Renderer) !void {
        if (!enableValidationLayers) return;

        // Extension function: not exported by vulkan-1.lib, loaded at runtime.
        const createDebugUtilsMessenger: c.PFN_vkCreateDebugUtilsMessengerEXT =
            @ptrCast(c.vkGetInstanceProcAddr(self.context.instance, "vkCreateDebugUtilsMessengerEXT"));
        const createFn = createDebugUtilsMessenger orelse return error.ExtensionNotPresent;

        const createInfo = debugMessengerCreateInfo();
        try check(createFn(self.context.instance, &createInfo, null, &self.context.debugMessenger));
        std.debug.print("[*] Debug Messenger Created\n", .{});
    }

    fn selectPhysicalDevice(self: *Renderer) !void {
        var physicalDeviceObj: PhysicalDevices = PhysicalDevices.init(self.allocator);
        defer physicalDeviceObj.deinit();
        try physicalDeviceObj.getDevices(self.context.instance);
        const device = physicalDeviceObj.pickBestDevice();
        std.debug.print("[*] Selecting as best device:\n", .{});
        device.getDetails();
        // Copy the struct by value: it stays valid after the deferred deinit() frees the list.
        self.context.physicalDevice = device.*;
    }

    fn createVulkanSurface(self: *Renderer) !void {
        const createSurfaceInfo: c.VkWin32SurfaceCreateInfoKHR = .{
            .sType = c.VK_STRUCTURE_TYPE_WIN32_SURFACE_CREATE_INFO_KHR,
            .flags = 0,
            .pNext = null,
            .hinstance = self.window.?.instance,
            .hwnd = self.window.?.hwnd,
        };

        try check(c.vkCreateWin32SurfaceKHR(self.context.instance, &createSurfaceInfo, null, &self.context.surface));
        std.debug.print("[*] Surface created\n", .{});
    }

    fn createLogicalDevice(self: *Renderer) !void {
        // Loking for a graphical queue
        self.context.logicalDevice = try LogicalDevice.init(self.allocator, self.context.physicalDevice, self.context.surface);
        if (self.context.logicalDevice.isInit()) {
            std.debug.print("[*] Logical device created\n", .{});
        }
    }

    fn createFrames(self: *Renderer) !void {
        self.context.frames = try self.allocator.alloc(FrameData, self.frameFlightCount);
        for (0..self.frameFlightCount) |index| {
            self.context.frames[index] = try FrameData.init(self.context.logicalDevice);
        }
        std.debug.print("[*] Frames created\n", .{});
    }

    fn createVMA(self: *Renderer) !void {
        const allocatorInfo: c.VmaAllocatorCreateInfo = .{
            .physicalDevice = self.context.physicalDevice.deviceHandler,
            .device = self.context.logicalDevice.deviceHandler,
            .instance = self.context.instance,
            .vulkanApiVersion = c.VK_API_VERSION_1_3,
        };
        try check(c.vmaCreateAllocator(&allocatorInfo, &self.context.vmaAlloc));
    }

    fn createVulkanInstance(self: *Renderer) !void {
        if (enableValidationLayers and !try checkValidationLayerSupport(self.allocator))
            return error.ValidationLayerNotAvailable;

        const extensions = [_][*:0]const u8{
            c.VK_KHR_SURFACE_EXTENSION_NAME,
            c.VK_KHR_WIN32_SURFACE_EXTENSION_NAME,
        } ++ if (enableValidationLayers) [_][*:0]const u8{c.VK_EXT_DEBUG_UTILS_EXTENSION_NAME} else [_][*:0]const u8{};
        const extensionCount: u32 = extensions.len;
        // Chained into the instance create info so vkCreateInstance and
        // vkDestroyInstance themselves are validated too.
        const debugCreateInfo = debugMessengerCreateInfo();
        const appInfo: c.VkApplicationInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_APPLICATION_INFO,
            .pNext = null,
            .pApplicationName = "Vulkan Engine",
            .pEngineName = "Vulkan Engine",
            .engineVersion = c.VK_MAKE_API_VERSION(0, 1, 0, 0),
            .apiVersion = c.VK_API_VERSION_1_3,
            .applicationVersion = c.VK_MAKE_API_VERSION(0, 1, 0, 0),
        };
        const createInfo: c.VkInstanceCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
            .pNext = if (enableValidationLayers) &debugCreateInfo else null,
            .pApplicationInfo = &appInfo,
            .enabledExtensionCount = extensionCount,
            .ppEnabledExtensionNames = &extensions,
            .enabledLayerCount = if (enableValidationLayers) validationLayers.len else 0,
            .ppEnabledLayerNames = if (enableValidationLayers) &validationLayers else null,
        };

        try check(c.vkCreateInstance(&createInfo, null, &self.context.instance));
        std.debug.print("[*] Vulkan Instance Created\n", .{});
    }

    fn createSwapchain(self: *Renderer) !void {
        var surfaceCapabilities: c.VkSurfaceCapabilitiesKHR = .{};
        try check(c.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(self.context.physicalDevice.deviceHandler, self.context.surface, &surfaceCapabilities));
        self.context.surfaceCapabilities = surfaceCapabilities;
        const imageFormat: c.VkFormat = c.VK_FORMAT_B8G8R8A8_SRGB;
        // One image more than the minimum: with only 2 and FIFO, frames can fall into
        // alternating fast/slow presents (visible judder). maxImageCount 0 = no limit.
        var imageCount = surfaceCapabilities.minImageCount + 1;
        if (surfaceCapabilities.maxImageCount != 0) imageCount = @min(imageCount, surfaceCapabilities.maxImageCount);
        const swapchainCreateInfo: c.VkSwapchainCreateInfoKHR = .{
            .sType = c.VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
            .surface = self.context.surface,
            .minImageCount = imageCount,
            .imageFormat = imageFormat,
            .imageColorSpace = c.VK_COLORSPACE_SRGB_NONLINEAR_KHR,
            .imageExtent = surfaceCapabilities.currentExtent,
            .imageArrayLayers = 1,
            .imageUsage = c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,
            .preTransform = c.VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR,
            .compositeAlpha = c.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,
            .presentMode = c.VK_PRESENT_MODE_FIFO_KHR,
        };
        try check(c.vkCreateSwapchainKHR(
            self.context.logicalDevice.deviceHandler,
            &swapchainCreateInfo,
            null,
            &self.context.swapchain,
        ));
        std.debug.print("[*] Swapchain created\n", .{});
    }

    // Everything whose lifetime is tied to the swapchain extent
    fn destroySwapchain(self: *Renderer) void {
        const dev = self.context.logicalDevice.deviceHandler;

        self.destroyDepth();

        for (self.context.renderSemaphores) |sem| c.vkDestroySemaphore(dev, sem, null);
        for (self.context.swapchainImageViews) |view| c.vkDestroyImageView(dev, view, null);

        c.vkDestroySwapchainKHR(dev, self.context.swapchain, null);

        self.allocator.free(self.context.renderSemaphores);
        self.allocator.free(self.context.swapchainImageViews);
        self.allocator.free(self.context.swapchainImages);
    }

    pub fn recreateSwapchain(self: *Renderer) !void {
        // Ask the surface directly: this is the source of truth, not WM_SIZE
        var caps: c.VkSurfaceCapabilitiesKHR = .{};
        if (self.context.surface == null) return;
        try check(c.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(
            self.context.physicalDevice.deviceHandler,
            self.context.surface,
            &caps,
        ));

        // Minimized (0x0): keep the old swapchain, try again next frame
        if (caps.currentExtent.width == 0 or caps.currentExtent.height == 0) return;

        _ = c.vkDeviceWaitIdle(self.context.logicalDevice.deviceHandler);

        self.destroySwapchain();
        try self.createSwapchain();
        try self.createSwapchainImagesViews();
        try self.createDepth(); // must match the new extent

        self.window.?.clearResized();
    }

    fn createSwapchainImagesViews(self: *Renderer) !void {
        // Get the swapchain images first
        var imageCount: u32 = 0;
        try check(c.vkGetSwapchainImagesKHR(self.context.logicalDevice.deviceHandler, self.context.swapchain, &imageCount, null));
        self.context.swapchainImages = try self.allocator.alloc(c.VkImage, imageCount);
        try check(c.vkGetSwapchainImagesKHR(self.context.logicalDevice.deviceHandler, self.context.swapchain, &imageCount, self.context.swapchainImages.ptr));
        // Create image views for each image
        self.context.swapchainImageViews = try self.allocator.alloc(c.VkImageView, self.context.swapchainImages.len);
        const componentsInfo: c.VkComponentMapping = .{
            .r = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .g = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .b = c.VK_COMPONENT_SWIZZLE_IDENTITY,
            .a = c.VK_COMPONENT_SWIZZLE_IDENTITY,
        };

        const resourceRange: c.VkImageSubresourceRange = .{
            .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT,
            .baseMipLevel = 0,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = 1,
        };

        for (self.context.swapchainImageViews, 0..) |*imageView, index| {
            const imageViewCreateInfo: c.VkImageViewCreateInfo = .{
                .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
                .image = self.context.swapchainImages[index],
                .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
                .format = c.VK_FORMAT_B8G8R8A8_SRGB,
                .components = componentsInfo,
                .subresourceRange = resourceRange,
            };
            try check(c.vkCreateImageView(self.context.logicalDevice.deviceHandler, &imageViewCreateInfo, null, imageView));
            std.debug.print("[*] ImageView created\n", .{});
        }
        self.context.renderSemaphores = try self.allocator.alloc(c.VkSemaphore, imageCount);
        const semaphoreInfo: c.VkSemaphoreCreateInfo = .{ .sType = c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO };
        for (self.context.renderSemaphores) |*sem| {
            try check(c.vkCreateSemaphore(self.context.logicalDevice.deviceHandler, &semaphoreInfo, null, sem));
        }
    }

    fn createTextureContext(self: *Renderer) !void {
        const dev = self.context.logicalDevice.deviceHandler;

        const commandPoolInfo: c.VkCommandPoolCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
            .flags = c.VK_COMMAND_POOL_CREATE_TRANSIENT_BIT,
            .queueFamilyIndex = self.context.logicalDevice.queueFamilyIndex,
        };
        try check(c.vkCreateCommandPool(dev, &commandPoolInfo, null, &self.context.textureCommandPool));

        const samplerInfo: c.VkSamplerCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
            .magFilter = c.VK_FILTER_LINEAR,
            .minFilter = c.VK_FILTER_LINEAR,
            .mipmapMode = c.VK_SAMPLER_MIPMAP_MODE_LINEAR,
            .addressModeU = c.VK_SAMPLER_ADDRESS_MODE_REPEAT,
            .addressModeV = c.VK_SAMPLER_ADDRESS_MODE_REPEAT,
            .addressModeW = c.VK_SAMPLER_ADDRESS_MODE_REPEAT,
            .maxLod = c.VK_LOD_CLAMP_NONE,
        };
        try check(c.vkCreateSampler(dev, &samplerInfo, null, &self.context.sampler));

        const bindings = [_]c.VkDescriptorSetLayoutBinding{
            .{
                .binding = 0,
                .descriptorType = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
                .descriptorCount = 1,
                .stageFlags = c.VK_SHADER_STAGE_FRAGMENT_BIT,
            },
            .{
                .binding = 1,
                .descriptorType = c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
                .descriptorCount = 1,
                .stageFlags = c.VK_SHADER_STAGE_FRAGMENT_BIT,
            },
        };
        const layoutInfo: c.VkDescriptorSetLayoutCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
            .bindingCount = bindings.len,
            .pBindings = &bindings,
        };
        try check(c.vkCreateDescriptorSetLayout(dev, &layoutInfo, null, &self.context.descriptorSetLayout));

        // Pools are created on demand, as objects need descriptor sets
        self.descriptorAllocator.device = dev;

        const white = [4]u8{ 255, 255, 255, 255 };
        self.defaultTexture = try Texture.init(self.getUploadContext(), &white, 1, 1);
    }

    /// GPU time of a recent frame in ms, or null if timestamps aren't available (yet).
    pub fn gpuFrameMs(self: *const Renderer) ?f32 {
        return self.gpuTimer.lastMs;
    }

    pub fn getUploadContext(self: Renderer) UploadContext {
        return .{
            .device = self.context.logicalDevice.deviceHandler,
            .pool = self.context.textureCommandPool,
            .queue = self.context.logicalDevice.deviceQueue,
            .vma = self.context.vmaAlloc,
        };
    }

    // Depth buffer: one image shared by the frames in flight, sized to the swapchain.
    // Needs surfaceCapabilities, so it must run after createSwapchain().
    fn createDepth(self: *Renderer) !void {
        const extent = self.context.surfaceCapabilities.currentExtent;
        const imageInfo: c.VkImageCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
            .imageType = c.VK_IMAGE_TYPE_2D,
            .format = depth_format,
            .extent = .{ .width = extent.width, .height = extent.height, .depth = 1 },
            .mipLevels = 1,
            .arrayLayers = 1,
            .samples = c.VK_SAMPLE_COUNT_1_BIT,
            .tiling = c.VK_IMAGE_TILING_OPTIMAL,
            .usage = c.VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT,
            .initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED,
        };
        const allocInfo: c.VmaAllocationCreateInfo = .{
            .usage = c.VMA_MEMORY_USAGE_AUTO,
            .flags = c.VMA_ALLOCATION_CREATE_DEDICATED_MEMORY_BIT,
            .priority = 1.0,
        };
        try check(c.vmaCreateImage(
            self.context.vmaAlloc,
            &imageInfo,
            &allocInfo,
            &self.context.depthImage,
            &self.context.depthAlloc,
            null,
        ));

        const viewInfo: c.VkImageViewCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
            .image = self.context.depthImage,
            .viewType = c.VK_IMAGE_VIEW_TYPE_2D,
            .format = depth_format,
            .subresourceRange = .{
                .aspectMask = c.VK_IMAGE_ASPECT_DEPTH_BIT,
                .baseMipLevel = 0,
                .levelCount = 1,
                .baseArrayLayer = 0,
                .layerCount = 1,
            },
        };
        try check(c.vkCreateImageView(self.context.logicalDevice.deviceHandler, &viewInfo, null, &self.context.depthView));
        std.debug.print("[*] Depth buffer created\n", .{});
    }

    fn destroyDepth(self: *Renderer) void {
        c.vkDestroyImageView(self.context.logicalDevice.deviceHandler, self.context.depthView, null);
        c.vmaDestroyImage(self.context.vmaAlloc, self.context.depthImage, self.context.depthAlloc);
    }

    // Uploads the mesh and texture of every object that has no GPU copy yet. Objects
    // are only ever appended to the scene, so the new ones are always at the end.
    fn syncMeshes(self: *Renderer, scene: *const Scene) !void {
        const dev = self.context.logicalDevice.deviceHandler;
        for (scene.objects.items[self.gpuMeshes.items.len..]) |object| {
            const mesh = object.mesh;
            var vertexBuffer = try Buffer.init(self.context.vmaAlloc, std.mem.sliceAsBytes(mesh.vertices), c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
            errdefer vertexBuffer.clean(self.context.vmaAlloc);
            var indexBuffer = try Buffer.init(self.context.vmaAlloc, std.mem.sliceAsBytes(mesh.indices), c.VK_BUFFER_USAGE_INDEX_BUFFER_BIT);
            errdefer indexBuffer.clean(self.context.vmaAlloc);
            var materialBuffer = try Buffer.init(self.context.vmaAlloc, std.mem.asBytes(&object.material), c.VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT);
            errdefer materialBuffer.clean(self.context.vmaAlloc);

            var texture: ?Texture = null;
            if (object.texture) |image| {
                texture = try Texture.init(self.getUploadContext(), image.pixels, image.width, image.height);
            }
            errdefer if (texture) |*t| t.clean(dev, self.context.vmaAlloc);

            // One descriptor set per object, pointing at its texture
            const descriptorSet = try self.descriptorAllocator.allocate(self.context.descriptorSetLayout);

            const view = if (texture) |t| t.view else self.defaultTexture.?.view;
            const imageInfo: c.VkDescriptorImageInfo = .{
                .sampler = self.context.sampler,
                .imageView = view,
                .imageLayout = c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
            };

            const materialInfo: c.VkDescriptorBufferInfo = .{
                .buffer = materialBuffer.handle,
                .offset = 0,
                .range = @sizeOf(@TypeOf(object.material)),
            };

            const write = [_]c.VkWriteDescriptorSet{
                .{
                    .sType = c.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
                    .dstSet = descriptorSet,
                    .dstBinding = 0,
                    .descriptorCount = 1,
                    .descriptorType = c.VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
                    .pImageInfo = &imageInfo,
                },
                .{
                    .sType = c.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
                    .dstSet = descriptorSet,
                    .dstBinding = 1,
                    .descriptorCount = 1,
                    .descriptorType = c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
                    .pBufferInfo = &materialInfo,
                },
            };
            c.vkUpdateDescriptorSets(dev, write.len, &write, 0, null);

            try self.gpuMeshes.append(self.allocator, .{
                .vertexBuffer = vertexBuffer,
                .indexBuffer = indexBuffer,
                .indexCount = @intCast(mesh.indices.len),
                .materialUbo = materialBuffer,
                .material = object.material,
                .texture = texture,
                .descriptorSet = descriptorSet,
            });
            std.debug.print("[*] Mesh uploaded ({d} vertices)\n", .{mesh.vertices.len});
        }
    }

    fn syncMaterials(self: *Renderer, scene: *const Scene) !void {
        var waited = false;
        for (scene.objects.items, self.gpuMeshes.items) |*object, *mesh| {
            const bytes = std.mem.asBytes(&object.material);
            if (std.mem.eql(u8, bytes, std.mem.asBytes(&mesh.material))) continue;

            // The other frame in flight may still be reading the old values
            if (!waited) {
                try check(c.vkDeviceWaitIdle(self.context.logicalDevice.deviceHandler));
                waited = true;
            }
            try check(c.vmaCopyMemoryToAllocation(self.context.vmaAlloc, bytes.ptr, mesh.materialUbo.alloc, 0, bytes.len));
            mesh.material = object.material;
        }
    }

    fn createMainShader(self: *Renderer, vertexPath: []const u8, fragmentPath: []const u8) !void {
        self.mainShader = try Shader.init(self.io, self.allocator, self.context.logicalDevice, &.{
            .{ .path = vertexPath, .stage = c.VK_SHADER_STAGE_VERTEX_BIT },
            .{ .path = fragmentPath, .stage = c.VK_SHADER_STAGE_FRAGMENT_BIT },
        });
    }

    fn createPipeline(self: *Renderer) !void {
        // Vulkan only guarantees 128 bytes of push constants; this block is bigger
        const limit = self.context.physicalDevice.deviceProperties.limits.maxPushConstantsSize;
        if (Pipeline.pushConstantsSize > limit) {
            std.debug.print("[-] Push constants need {d} bytes, this GPU allows {d}\n", .{ Pipeline.pushConstantsSize, limit });
            return error.PushConstantsTooLarge;
        }

        self.mainPipeline = try Pipeline.init(
            self.context.logicalDevice.deviceHandler,
            c.VK_FORMAT_B8G8R8A8_SRGB,
            depth_format,
            self.context.descriptorSetLayout,
            self.mainShader.?,
        );
    }

    fn setupImgui(self: *Renderer) !void {
        try self.gui.init(.{
            .hwnd = self.window.?.hwnd,
            .instance = self.context.instance,
            .physicalDevice = self.context.physicalDevice.deviceHandler,
            .device = self.context.logicalDevice,
            .imageCount = @intCast(self.context.swapchainImages.len),
            .colorFormat = c.VK_FORMAT_B8G8R8A8_SRGB,
            .depthFormat = depth_format,
            .allocator = self.allocator,
        });
    }
};
