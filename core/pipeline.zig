const std = @import("std");
const c = @import("c");
const scene = @import("scene.zig");
const check = @import("vkResult.zig").check;

const Vertex = @import("vertex.zig").Vertex;
const Shader = @import("shader.zig").Shader;

pub const Pipeline = struct {
    pipelineHandle: c.VkPipeline,
    layout: c.VkPipelineLayout,

    // Push constant block layout. Must match vertex.glsl and frag.glsl.
    //   0..63    viewProj (vertex)    pushed once per frame
    //   64..127  model    (vertex)    pushed per object
    //   128..175 Lighting (fragment)  pushed once per frame
    //   176..179 unlit    (fragment)  pushed per object (u32: 0 or 1)
    // Push constants keep their values between draws, so per-frame data is only pushed once.
    pub const viewProjOffset = 0;
    pub const modelOffset = 64;
    pub const lightingOffset = 128;
    pub const unlitOffset = lightingOffset + @sizeOf(scene.Lighting);
    pub const pushConstantsSize = unlitOffset + @sizeOf(u32);

    /// mesh: draws vertex buffers, nearest pixel wins.
    /// sky:  no vertex buffer, fills only the pixels nothing else was drawn on.
    pub const Kind = enum { mesh, sky };

    pub fn init(device: c.VkDevice, colorFormat: c.VkFormat, depthFormat: c.VkFormat, setLayout: c.VkDescriptorSetLayout, shader: Shader, kind: Kind) !Pipeline {
        var retPipeline = std.mem.zeroes(Pipeline);
        const stages = shader.getStages();

        const binding: c.VkVertexInputBindingDescription = .{
            .binding = 0,
            .stride = @sizeOf(Vertex),
            .inputRate = c.VK_VERTEX_INPUT_RATE_VERTEX,
        };
        const attrs = [_]c.VkVertexInputAttributeDescription{
            .{ .location = 0, .binding = 0, .format = c.VK_FORMAT_R32G32B32_SFLOAT, .offset = @offsetOf(Vertex, "pos") },
            .{ .location = 1, .binding = 0, .format = c.VK_FORMAT_R32G32B32_SFLOAT, .offset = @offsetOf(Vertex, "normal") },
            .{ .location = 2, .binding = 0, .format = c.VK_FORMAT_R32G32_SFLOAT, .offset = @offsetOf(Vertex, "uv") },
        };

        const vertexInput: c.VkPipelineVertexInputStateCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
            .vertexBindingDescriptionCount = if (kind == .mesh) 1 else 0,
            .pVertexBindingDescriptions = &binding,
            .vertexAttributeDescriptionCount = if (kind == .mesh) attrs.len else 0,
            .pVertexAttributeDescriptions = &attrs,
        };

        const inputAssembly: c.VkPipelineInputAssemblyStateCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
            .topology = c.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST,
            .primitiveRestartEnable = c.VK_FALSE,
        };

        const depthStencil: c.VkPipelineDepthStencilStateCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
            .depthTestEnable = 1,
            .depthWriteEnable = if (kind == .mesh) 1 else 0,
            // The sky sits at exactly the depth the buffer is cleared to, so it needs the "or equal"
            .depthCompareOp = if (kind == .mesh) c.VK_COMPARE_OP_LESS else c.VK_COMPARE_OP_LESS_OR_EQUAL,
            .stencilTestEnable = 0,
        };

        const viewportState: c.VkPipelineViewportStateCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
            .viewportCount = 1,
            .scissorCount = 1,
        };

        const rasterizer: c.VkPipelineRasterizationStateCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
            .depthClampEnable = c.VK_FALSE,
            .rasterizerDiscardEnable = c.VK_FALSE,
            .polygonMode = c.VK_POLYGON_MODE_FILL,
            .cullMode = c.VK_CULL_MODE_NONE,
            .frontFace = c.VK_FRONT_FACE_COUNTER_CLOCKWISE,
            .depthBiasEnable = c.VK_FALSE,
            .lineWidth = 1.0, // must be set explicitly: 0 is invalid
        };

        const multisample: c.VkPipelineMultisampleStateCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
            .rasterizationSamples = c.VK_SAMPLE_COUNT_1_BIT,
            .sampleShadingEnable = c.VK_FALSE,
        };

        const blendAttachment: c.VkPipelineColorBlendAttachmentState = .{
            .blendEnable = c.VK_FALSE,
            .colorWriteMask = c.VK_COLOR_COMPONENT_R_BIT | c.VK_COLOR_COMPONENT_G_BIT |
                c.VK_COLOR_COMPONENT_B_BIT | c.VK_COLOR_COMPONENT_A_BIT,
        };
        const colorBlend: c.VkPipelineColorBlendStateCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
            .logicOpEnable = c.VK_FALSE,
            .attachmentCount = 1,
            .pAttachments = &blendAttachment,
        };

        const dynamicStates = [_]c.VkDynamicState{
            c.VK_DYNAMIC_STATE_VIEWPORT,
            c.VK_DYNAMIC_STATE_SCISSOR,
        };
        const dynamicState: c.VkPipelineDynamicStateCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
            .dynamicStateCount = dynamicStates.len,
            .pDynamicStates = &dynamicStates,
        };

        const pcRanges = [_]c.VkPushConstantRange{
            .{
                .stageFlags = c.VK_SHADER_STAGE_VERTEX_BIT,
                .offset = viewProjOffset,
                .size = lightingOffset, // viewProj + model
            },
            .{
                .stageFlags = c.VK_SHADER_STAGE_FRAGMENT_BIT,
                .offset = lightingOffset,
                .size = pushConstantsSize - lightingOffset, // Lighting + unlit
            },
        };

        const layoutInfo: c.VkPipelineLayoutCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
            .pPushConstantRanges = &pcRanges,
            .pushConstantRangeCount = pcRanges.len,
            .setLayoutCount = 1,
            .pSetLayouts = &setLayout,
        };
        try check(c.vkCreatePipelineLayout(device, &layoutInfo, null, &retPipeline.layout));
        errdefer c.vkDestroyPipelineLayout(device, retPipeline.layout, null);

        const colorFormats = [_]c.VkFormat{colorFormat};
        const pipelineRenderingInfo: c.VkPipelineRenderingCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO,
            .colorAttachmentCount = 1,
            .pColorAttachmentFormats = &colorFormats,
            .depthAttachmentFormat = depthFormat,
        };

        const pipelineCreateInfo: c.VkGraphicsPipelineCreateInfo = .{
            .sType = c.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
            .pNext = &pipelineRenderingInfo, //Extending the pipeline creation so pipeline knows what format to render
            .stageCount = @intCast(stages.len),
            .pStages = stages.ptr,
            .pVertexInputState = &vertexInput,
            .pInputAssemblyState = &inputAssembly,
            .pViewportState = &viewportState,
            .pRasterizationState = &rasterizer,
            .pMultisampleState = &multisample,
            .pDepthStencilState = &depthStencil,
            .pColorBlendState = &colorBlend,
            .pDynamicState = &dynamicState,
            .layout = retPipeline.layout,
            .renderPass = null, // dynamic rendering: no render pass
            .subpass = 0,
            .basePipelineHandle = null,
            .basePipelineIndex = -1,
        };

        try check(c.vkCreateGraphicsPipelines(device, null, 1, &pipelineCreateInfo, null, &retPipeline.pipelineHandle));
        return retPipeline;
    }

    pub fn clean(self: *Pipeline, device: c.VkDevice) void {
        c.vkDestroyPipeline(device, self.pipelineHandle, null);
        c.vkDestroyPipelineLayout(device, self.layout, null);
    }
};
