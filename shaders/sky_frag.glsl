#version 450
layout(location = 0) in vec3 vDir; // direction this pixel looks in, world space
layout(location = 0) out vec4 outColor;
layout(set = 0, binding = 0) uniform samplerCube sky;

void main() {
    // Cubemaps are left-handed and our world is right-handed: without flipping z
    // the sky would be mirrored
    outColor = texture(sky, vec3(vDir.xy, -vDir.z));
}
