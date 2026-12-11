#version 450
// The camera's right, up and forward axes. Right and up are scaled to the field of view,
// so right + up + forward points at the top-right corner of the screen.
layout(push_constant) uniform PC { mat4 cameraAxes; } pc;
layout(location = 0) out vec3 vDir;

// One triangle that covers the whole screen, made up here: no vertex buffer needed.
void main() {
    vec2 uv = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    vec2 screen = uv * 2.0 - 1.0; // -1..1, y pointing down
    vDir = mat3(pc.cameraAxes) * vec3(screen.x, -screen.y, 1.0);
    // z = 1 is the farthest possible depth: the sky is behind everything
    gl_Position = vec4(screen, 1.0, 1.0);
}
