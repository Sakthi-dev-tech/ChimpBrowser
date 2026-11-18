const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ========================================
    // DECLARE CEF MODULE
    // ========================================
    const cef_root = b.option(
        []const u8,
        "cef-root",
        "Absolute path to the extracted CEF distribution",
    ) orelse @panic("Pass -Dcef-root=/absolute/path/to/cef");
    const cef_release = b.pathJoin(&.{ cef_root, "Release" });

    const cef_translaion = b.addTranslateC(.{ .root_source_file = b.path("src/bindings/cef.h"), .link_libc = true, .target = target, .optimize = optimize });
    cef_translaion.addIncludePath(.{ .cwd_relative = cef_root });

    const cef_module = cef_translaion.createModule();
    cef_module.addLibraryPath(.{ .cwd_relative = cef_release });
    cef_module.linkSystemLibrary("cef", .{});
    cef_module.addRPath(.{ .cwd_relative = cef_release });

    // libadwaita includes GTK, so both imports can share these bindings.
    const ui_translation = b.addTranslateC(.{
        .root_source_file = b.path("src/bindings/libadwaita.h"),
        .link_libc = true,
        .target = target,
        .optimize = optimize,
    });
    const ui_module = ui_translation.createModule();
    const ui_flags = b.run(&.{ "pkg-config", "--cflags", "--libs", "libadwaita-1" });
    var flags = std.mem.tokenizeAny(u8, ui_flags, " \t\r\n");
    while (flags.next()) |flag| {
        if (std.mem.startsWith(u8, flag, "-I")) {
            ui_translation.addIncludePath(.{ .cwd_relative = flag[2..] });
        } else if (std.mem.startsWith(u8, flag, "-D")) {
            ui_translation.defineCMacroRaw(flag[2..]);
        } else if (std.mem.startsWith(u8, flag, "-l")) {
            ui_module.linkSystemLibrary(flag[2..], .{ .use_pkg_config = .no });
        } else if (std.mem.startsWith(u8, flag, "-L")) {
            ui_module.addLibraryPath(.{ .cwd_relative = flag[2..] });
        }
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
            .imports = &.{ .{ .name = "cef", .module = cef_module }, .{ .name = "gtk", .module = ui_module }, .{ .name = "adw", .module = ui_module } },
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
