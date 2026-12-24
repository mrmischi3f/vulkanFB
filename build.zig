const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const cpp_flags: []const []const u8 = &.{"-std=c++17"};
    const c_flags: []const []const u8 = &.{"-std=c99"};
    const boxc_flags: []const []const u8 = &.{"-std=gnu17"};

    // Vulkan SDK root, used to link against the loader (vulkan-1.lib).
    // Defaults to the VULKAN_SDK env var set by the SDK installer.
    // Env vars aren't tracked by the configure cache, so reading one poisons it
    // (configure re-runs every build) to avoid reusing a stale SDK path.
    const vulkan_sdk = b.option([]const u8, "vulkan-sdk", "Path to the Vulkan SDK (defaults to $VULKAN_SDK)") orelse blk: {
        b.graph.poisonCache();
        break :blk b.graph.environ_map.get("VULKAN_SDK");
    };

    // ---- shaders: GLSL -> SPIR-V with glslc, installed to zig-out/shaders ----
    const Shader = struct { src: []const u8, stage: []const u8, out: []const u8 };
    const shaders = [_]Shader{
        .{ .src = "vertex.glsl", .stage = "vertex", .out = "vertex.spv" },
        .{ .src = "frag.glsl", .stage = "fragment", .out = "fragment.spv" },
        .{ .src = "sky_vertex.glsl", .stage = "vertex", .out = "sky_vertex.spv" },
        .{ .src = "sky_frag.glsl", .stage = "fragment", .out = "sky_fragment.spv" },
    };
    for (shaders) |sh| {
        const compile = b.addSystemCommand(&.{ "glslc", "--target-env=vulkan1.3" });
        compile.addArg(b.fmt("-fshader-stage={s}", .{sh.stage})); // must come before the input file
        compile.addFileArg(b.path(b.fmt("shaders/{s}", .{sh.src})));
        compile.addArg("-o");
        const spv = compile.addOutputFileArg(sh.out);

        const install = b.addInstallFileWithDir(spv, .{ .custom = "shaders" }, sh.out);
        b.getInstallStep().dependOn(&install.step);
    }

    const box3d = b.addLibrary(.{
        .name = "box3d",
        .linkage = .static,
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    box3d.root_module.addIncludePath(b.path("deps/box3d/include"));
    box3d.root_module.addCSourceFiles(.{
        .root = b.path("deps/box3d/src"),
        .files = &.{
            "aabb.c",
            "arena_allocator.c",
            "bitset.c",
            "block_allocator.c",
            "body.c",
            "broad_phase.c",
            "capsule.c",
            "compound.c",
            "constraint_graph.c",
            "contact.c",
            "contact_solver.c",
            "convex_manifold.c",
            "core.c",
            "distance.c",
            "distance_joint.c",
            "dynamic_tree.c",
            "height_field.c",
            "hull.c",
            "id_pool.c",
            "island.c",
            "joint.c",
            "manifold.c",
            "math_functions.c",
            "mesh.c",
            "mesh_contact.c",
            "motor_joint.c",
            "mover.c",
            "parallel_for.c",
            "parallel_joint.c",
            "physics_world.c",
            "prismatic_joint.c",
            "recording.c",
            "recording_replay.c",
            "world_snapshot.c",
            "revolute_joint.c",
            "scheduler.c",
            "sensor.c",
            "shape.c",
            "simd.c",
            "solver.c",
            "solver_set.c",
            "sphere.c",
            "spherical_joint.c",
            "table.c",
            "timer.c",
            "triangle_manifold.c",
            "types.c",
            "weld_joint.c",
            "wheel_joint.c",
        },
        .flags = boxc_flags,
    });

    const exe = b.addExecutable(.{
        .name = "gl",
        .root_module = b.createModule(.{
            .root_source_file = b.path("main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });

    // Header folders, used both for the Zig bindings and for compiling the C/C++ sources
    const include_dirs = [_][]const u8{
        "deps/include", // Vulkan headers
        "deps/vma",
        "deps/imgui",
        "deps/imguizmo",
        "deps/cgltf",
        "deps/stb",
        "deps/box3d/include",
    };

    // ---- C headers -> Zig ----
    // Zig 0.17 removed @cImport: the headers in c.h are translated ahead of time by a
    // build step, and the result is exposed to Zig as the "c" module.
    const translate_c = b.addTranslateC(.{
        .root_source_file = b.path("c.h"),
        .target = target,
        .optimize = optimize,
    });
    for (include_dirs) |dir| translate_c.addIncludePath(b.path(dir));
    translate_c.defineCMacro("VK_USE_PLATFORM_WIN32_KHR", "1");
    // Declare Win32 handles (HWND, HINSTANCE, ...) as plain void* so they match
    // the ?*anyopaque handles in window.zig without casting.
    translate_c.defineCMacro("NO_STRICT", "1");
    exe.root_module.addImport("c", translate_c.createModule());

    // `zig build translate-c` writes the generated bindings to zig-out/c.zig
    // so they can be browsed (the build itself uses them from the cache).
    const translate_c_step = b.step("translate-c", "Write the translated C bindings to zig-out/c.zig");
    translate_c_step.dependOn(&b.addInstallFile(translate_c.getOutput(), "c.zig").step);

    // ---- C/C++ dependencies, compiled into the exe ----
    for (include_dirs) |dir| exe.root_module.addIncludePath(b.path(dir));

    // Header-only libraries: each has one file that compiles its implementation
    exe.root_module.addCSourceFile(.{ .file = b.path("deps/vma/vma.cpp"), .flags = cpp_flags });
    exe.root_module.addCSourceFile(.{ .file = b.path("deps/cgltf/cgltf_impl.c"), .flags = c_flags });
    exe.root_module.addCSourceFile(.{ .file = b.path("deps/stb/stb_image_impl.c"), .flags = c_flags });

    // Dear ImGui, its Vulkan/Win32 backends, the dear_bindings C API and our WndProc shim
    exe.root_module.addCSourceFiles(.{
        .root = b.path("deps/imgui"),
        .files = &.{
            "imgui.cpp",
            "imgui_draw.cpp",
            "imgui_tables.cpp",
            "imgui_widgets.cpp",
            "imgui_demo.cpp",
            "imgui_impl_vulkan.cpp",
            "imgui_impl_win32.cpp",
            "dcimgui.cpp",
            "dcimgui_impl_vulkan.cpp",
            "dcimgui_impl_win32.cpp",
            "wndproc_shim.cpp",
        },
        .flags = cpp_flags,
    });

    // ImGuizmo (C++, built on ImGui) plus the small C wrapper Zig calls
    exe.root_module.addCSourceFiles(.{
        .root = b.path("deps/imguizmo"),
        .files = &.{ "ImGuizmo.cpp", "imguizmo_c.cpp" },
        .flags = cpp_flags,
    });
    exe.root_module.link_libcpp = true;

    // ---- system libraries ----
    if (vulkan_sdk) |sdk| {
        exe.root_module.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "Lib" }) });
    } else {
        exe.step.dependOn(&b.addFail("Vulkan SDK not found: install it (sets VULKAN_SDK), or pass -Dvulkan-sdk=<path>").step);
    }
    exe.root_module.linkLibrary(box3d);
    exe.root_module.linkSystemLibrary("vulkan-1", .{});
    exe.root_module.linkSystemLibrary("user32", .{});
    exe.root_module.linkSystemLibrary("gdi32", .{});
    exe.root_module.linkSystemLibrary("comdlg32", .{});
    exe.root_module.linkSystemLibrary("dwmapi", .{});
    exe.root_module.linkSystemLibrary("winmm", .{});

    //exe.subsystem = .Windows;

    b.installArtifact(exe);

    // ---- steps ----
    // Tests in files reachable from main.zig's `test` block
    const tests = b.addTest(.{ .root_module = exe.root_module });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_tests.step);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);
}
