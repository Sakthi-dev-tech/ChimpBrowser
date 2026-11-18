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

    const cef_translaion = b.addTranslateC(.{
        .root_source_file = b.path("src/cef_bindings/cef.h"),
        .link_libc = true,
        .target = target,
        .optimize = optimize
    });
    cef_translaion.addIncludePath(.{ .cwd_relative = cef_root });

    const cef_module = cef_translaion.createModule();
    cef_module.addLibraryPath(.{ .cwd_relative = cef_release });
    cef_module.linkSystemLibrary("cef", .{});
    cef_module.addRPath(.{ .cwd_relative = cef_release });

    // ========================================
    // DECLARE GTK MODULE 
    // ========================================
    const gtk_translation = b.addTranslateC(.{
        .root_source_file = b.path("src/gtk_bindings/gtk.h"),
        .link_libc = true,
        .target = target,
        .optimize = optimize
    });
    const gtk_cflags = b.run(&.{ "pkg-config", "--cflags", "gtk4" });
    var cflags = std.mem.tokenizeAny(u8, gtk_cflags, " \t\r\n");
    while (cflags.next()) |flag| {
        // Header translation needs include paths and macros, not compiler CPU flags.
        if (std.mem.startsWith(u8, flag, "-I")) {
            gtk_translation.addIncludePath(.{ .cwd_relative = flag[2..] });
        } else if (std.mem.startsWith(u8, flag, "-D")) {
            gtk_translation.defineCMacroRaw(flag[2..]);
        }
    }
    const gtk_module = gtk_translation.createModule();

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
