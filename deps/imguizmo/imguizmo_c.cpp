// C-linkage wrappers so Zig can call ImGuizmo (see imguizmo_c.h).
#include "imgui.h"
#include "ImGuizmo.h"

extern "C" {
#include "imguizmo_c.h"
}

static_assert(GIZMO_TRANSLATE == ImGuizmo::TRANSLATE, "GizmoOperation out of sync with ImGuizmo");
static_assert(GIZMO_ROTATE == ImGuizmo::ROTATE, "GizmoOperation out of sync with ImGuizmo");
static_assert(GIZMO_SCALE == ImGuizmo::SCALE, "GizmoOperation out of sync with ImGuizmo");
static_assert(GIZMO_LOCAL == ImGuizmo::LOCAL && GIZMO_WORLD == ImGuizmo::WORLD, "GizmoMode out of sync with ImGuizmo");

extern "C" void cImGuizmo_BeginFrame(void) { ImGuizmo::BeginFrame(); }

extern "C" void cImGuizmo_SetRect(float x, float y, float width, float height) {
    ImGuizmo::SetRect(x, y, width, height);
}

extern "C" void cImGuizmo_SetForegroundDrawList(void) {
    ImGuizmo::SetDrawlist(ImGui::GetForegroundDrawList());
}

extern "C" bool cImGuizmo_Manipulate(const float* view, const float* projection, GizmoOperation operation, GizmoMode mode, float* matrix) {
    return ImGuizmo::Manipulate(view, projection, (ImGuizmo::OPERATION)operation, (ImGuizmo::MODE)mode, matrix);
}

extern "C" bool cImGuizmo_IsUsing(void) { return ImGuizmo::IsUsing(); }

extern "C" bool cImGuizmo_IsOver(void) { return ImGuizmo::IsOver(); }
