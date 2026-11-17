const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ========================================
    // DECLARE CEF MODULE
    // ========================================
    const cef_module = b.createModule(.{ .root_source_file = b.path("src/cef_bindings/cef.zig"), .target = target, .optimize = optimize, .link_libc = true });

    const cef_root = b.option(
        []const u8,
        "cef-root",
        "Absolute path to the extracted CEF distribution",
    ) orelse @panic("Pass -Dcef-root=/absolute/path/to/cef");
    const cef_release = b.pathJoin(&.{ cef_root, "Release" });

    cef_module.addLibraryPath(.{ .cwd_relative = cef_release });
    cef_module.linkSystemLibrary("cef", .{});
    cef_module.addRPath(.{ .cwd_relative = cef_release });

    // ========================================
    // DECLARE GTK MODULE 
    // ========================================
    const gtk_module = b.createModule(.{
        .root_source_file = b.path("src/gtk_bindings/gtk.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    const gtk_libs = b.run(&.{
        "pkg-config",
        "--libs-only-l",
        "gtk4",
    });

    var libs = std.mem.tokenizeAny(u8, gtk_libs, " \t\r\n");
    while (libs.next()) |lib| {
        gtk_module.linkSystemLibrary(lib[2..], .{
            .use_pkg_config = .no,
        });
    }

    // ========================================
    // EXECUTABLE
    // ========================================
    const exe = b.addExecutable(.{
        .name = "ChimpBrowser",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "cef", .module = cef_module },
                .{ .name = "gtk", .module = gtk_module }
            },
        }),
    });

    b.installArtifact(exe);

    const run_step = b.step("run", "Run the app");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());

    const exe_tests = b.addTest(.{
        .root_module = exe.root_module,
    });
    const run_exe_tests = b.addRunArtifact(exe_tests);
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_exe_tests.step);
}
