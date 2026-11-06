const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const exe = b.addExecutable(.{
        .name = "gl",
        .root_module = b.createModule(.{
            .root_source_file = b.path("main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });

    exe.root_module.addIncludePath(b.path("deps/include"));
    exe.root_module.addIncludePath(b.path("deps/volk"));
    exe.root_module.addCSourceFile(.{
        .file = b.path("deps/volk/volk.c"),
        .flags = &.{"-DVK_USE_PLATFORM_WIN32_KHR"},
    });
    exe.root_module.addCMacro("VK_USE_PLATFORM_WIN32_KHR", "1");
    exe.root_module.linkSystemLibrary("user32", .{});

    //exe.subsystem = .Windows;

    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());

    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);
}
