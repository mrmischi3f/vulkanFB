#version 450
layout(location = 0) in vec3 vNormal;
layout(location = 1) in vec2 vUV;
layout(location = 2) in vec3 vFragPos;
layout(push_constant) uniform PC {
    layout(offset = 128) vec3 ambientColor; // after viewProj + model (see Pipeline)
    float ambientStrength;
    vec3 lightPos;
    float specularStrength;
    vec3 viewPos;     // camera position
    float shininess;
    uint unlit;       // offset 176, per object (see Pipeline.unlitOffset)
} pc;
layout(location = 0) out vec4 outColor;
layout(set = 0, binding = 0) uniform sampler2D baseColor;

void main() {
    vec4 tex = texture(baseColor, vUV);
    // Unlit objects (the light's marker) show their texture at full brightness
    if (pc.unlit != 0u) {
        outColor = vec4(tex.rgb, 1.0);
        return;
    }

    vec3 norm = normalize(vNormal);
    vec3 lightDir = normalize(pc.lightPos - vFragPos);   // direction toward the light, length 1
    float diff = max(dot(norm, lightDir), 0.0);          // 0..1

    // Specular (Blinn-Phong): strongest where the normal lines up with the half-way
    // vector between "toward the light" and "toward the camera"
    vec3 viewDir = normalize(pc.viewPos - vFragPos);
    vec3 halfDir = normalize(lightDir + viewDir);
    float spec = pow(max(dot(norm, halfDir), 0.0), pc.shininess);
    if (diff == 0.0) spec = 0.0;                         // no highlight on the side facing away from the light

    vec3 ambient = pc.ambientStrength * pc.ambientColor;
    // The highlight is reflected light, so it isn't tinted by the texture
    vec3 color = tex.rgb * (ambient + diff) + pc.specularStrength * spec;
    outColor = vec4(color, tex.a);
}