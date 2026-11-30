#version 450
layout(location = 0) in vec3 inPos;
layout(location = 1) in vec3 inNormal;
layout(location = 2) in vec2 inUV;
layout(push_constant) uniform PC {
    mat4 viewProj; // offset 0, once per frame
    mat4 model;    // offset 64, per object
} pc;
layout(location = 0) out vec3 outNormal;
layout(location = 1) out vec2 outUV;
layout(location = 2) out vec3 outFragPos;

void main() {
    gl_Position = pc.viewProj * pc.model * vec4(inPos, 1.0);
    outNormal = mat3(pc.model) * inNormal;
    outUV = inUV;
    outFragPos = (pc.model * vec4(inPos, 1.0)).xyz;
}