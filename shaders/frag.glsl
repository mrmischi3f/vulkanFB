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
    uint unlit;       // offset 176, per object (see Pipeline.unlitOffset)
} pc;
layout(location = 0) out vec4 outColor;

layout(set = 0, binding = 0) uniform sampler2D baseColor;
layout(set = 0, binding = 1) uniform Material {
    vec3 ambient;     // offset 0
    vec3 diffuse;     // offset 16
    vec3 specular;    // offset 32
    float shininess;  // offset 44 (packs into specular's slot)
} objMaterial;

void main() {
    vec4 tex = texture(baseColor, vUV);
    // Unlit objects (the light's marker) show their texture at full brightness
    if (pc.unlit != 0u) {
        outColor = vec4(tex.rgb, 1.0);
        return;
    }

    vec3 norm = normalize(vNormal);
    vec3 lightDir = normalize(pc.lightPos - vFragPos);
    float diff = max(dot(norm, lightDir), 0.0);

    // Blinn-Phong highlight
    vec3 viewDir = normalize(pc.viewPos - vFragPos);
    vec3 halfDir = normalize(lightDir + viewDir);
    // pow(0, 0) is undefined, so keep the exponent at least 1
    float spec = pow(max(dot(norm, halfDir), 0.0), max(objMaterial.shininess, 1.0));
    if (diff == 0.0) spec = 0.0;

    // Scene light settings (push constants) times this object's material colors
    vec3 ambient  = pc.ambientStrength * pc.ambientColor * objMaterial.ambient;
    vec3 diffuse  = diff * objMaterial.diffuse;
    vec3 specular = pc.specularStrength * spec * objMaterial.specular;

    // The texture tints ambient and diffuse; the highlight is reflected light, so it isn't tinted
    vec3 color = tex.rgb * (ambient + diffuse) + specular;
    outColor = vec4(color, tex.a);
}