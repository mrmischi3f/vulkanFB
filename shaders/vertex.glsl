#version 450
layout(location = 0) in vec3 inPos;
layout(location = 1) in vec3 inNormal;
layout(location = 2) in vec2 inUV;
layout(push_constant) uniform PC { mat4 mvp; } pc;
layout(location = 0) out vec3 outNormal;
layout(location = 1) out vec2 outUV;
void main() {
    gl_Position = pc.mvp * vec4(inPos, 1.0);
    outNormal = inNormal;
    outUV = inUV;
}