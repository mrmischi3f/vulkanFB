// C interface to the parts of ImGuizmo (C++) that the engine uses.
// Plain C on purpose: translate-c reads this through c.h. The implementation is
// imguizmo_c.cpp. Matrices are 16 floats, column-major (same layout as Mat4).
#pragma once
#include <stdbool.h>

// Values must match ImGuizmo::OPERATION / ImGuizmo::MODE (checked in imguizmo_c.cpp)
typedef enum {
    GIZMO_TRANSLATE = 7,   // TRANSLATE_X | TRANSLATE_Y | TRANSLATE_Z
    GIZMO_ROTATE = 120,    // ROTATE_X | ROTATE_Y | ROTATE_Z | ROTATE_SCREEN
    GIZMO_SCALE = 896,     // SCALE_X | SCALE_Y | SCALE_Z
} GizmoOperation;

typedef enum {
    GIZMO_LOCAL = 0,
    GIZMO_WORLD = 1,
} GizmoMode;

// Once per frame, after ImGui::NewFrame() and before Manipulate()
void cImGuizmo_BeginFrame(void);
// Screen area the gizmo maps to (normally the whole window)
void cImGuizmo_SetRect(float x, float y, float width, float height);
// Draw on top of everything, instead of inside the current ImGui window
void cImGuizmo_SetForegroundDrawList(void);
// Draws the gizmo for `matrix` and applies the user's drag to it. True if it changed.
bool cImGuizmo_Manipulate(const float* view, const float* projection, GizmoOperation operation, GizmoMode mode, float* matrix);
// True while the user drags the gizmo
bool cImGuizmo_IsUsing(void);
// True while the mouse is over the gizmo
bool cImGuizmo_IsOver(void);
