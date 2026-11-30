#version 450
layout(location = 0) in vec3 vNormal;
layout(location = 1) in vec2 vUV;
layout(push_constant) uniform PC {
    layout(offset = 64) vec3 ambientColor;
    float ambientStrength;
} pc;
layout(location = 0) out vec4 outColor;
layout(set = 0, binding = 0) uniform sampler2D baseColor;

void main() {
    vec4 tex = texture(baseColor, vUV);
    outColor = vec4(tex.rgb * pc.ambientColor * pc.ambientStrength, tex.a);
}