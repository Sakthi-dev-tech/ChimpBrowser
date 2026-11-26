const std = @import("std");
const Translator = @import("translate_c").Translator;

fn getCefRoot(b: *std.Build) []const u8 {
    const home = b.graph.environ_map.get("HOME") orelse
        @panic("HOME is not set");
    const root = b.pathJoin(&.{
        home,
        ".local/state/ChimpBrowser/cef",
        "cef_binary_156.0.30+g6028375+chromium-156.0.8078.96_linux64_minimal", // TODO: Make sure this is not hardcoded
    });

    const dir = std.Io.Dir.openDirAbsolute(b.graph.io, root, .{}) catch
        @panic("CEF directory is missing or inaccessible");
    dir.close(b.graph.io);

    return root;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const translate_c = b.dependency("translate_c", .{});

    // ========================================
    // DECLARE CEF MODULE
    // ========================================
    const cef_root = getCefRoot(b);
    const cef_release = b.pathJoin(&.{ cef_root, "Release" });

    const cef: Translator = .init(translate_c, .{
        .c_source_file = b.path("bindings/cef.h"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_system_libs = &.{.{ .name = "cef", .options = .{ .use_pkg_config = .no } }},
    });

    cef.addIncludePath(.{ .cwd_relative = cef_root });
    cef.mod.addLibraryPath(.{ .cwd_relative = cef_release });
    cef.mod.addRPathSpecial("$ORIGIN/lib");
    cef.mod.addRPathSpecial("$ORIGIN");

    // ========================================
    // DECLARE SDL3 UI MODULE
    // ========================================
    const ttf_root = b.pathJoin(&.{
        b.graph.environ_map.get("HOME") orelse @panic("HOME is not set"),
        ".local/state/ChimpBrowser/sdl3-ttf",
    });
    const ttf_lib = b.pathJoin(&.{ ttf_root, "lib" });
    const local_ttf = std.Io.Dir.openDirAbsolute(b.graph.io, ttf_lib, .{}) catch null;
    if (local_ttf) |dir| dir.close(b.graph.io);

    const ui: Translator = .init(translate_c, .{
        .c_source_file = b.path("bindings/ui.h"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_system_libs = &.{
            .{ .name = "sdl3", .options = .{ .use_pkg_config = .yes } },
            .{
                .name = if (local_ttf != null) "SDL3_ttf" else "sdl3-ttf",
                .options = .{ .use_pkg_config = if (local_ttf != null) .no else .yes },
            },
            .{ .name = "fontconfig", .options = .{ .use_pkg_config = .yes } },
        },
    });

    ui.addIncludePath(b.path("vendor/clay"));

    if (local_ttf != null) {
        ui.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ ttf_root, "include" }) });
        ui.mod.addLibraryPath(.{ .cwd_relative = ttf_lib });
        ui.mod.addRPath(.{ .cwd_relative = ttf_lib });
    }

    // ========================================
    // EXECUTABLE
    // ========================================
    const exe = b.addExecutable(.{
        .name = "ChimpBrowser",
        .use_llvm = true,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{ .{ .name = "cef", .module = cef.mod }, .{ .name = "ui", .module = ui.mod } },
        }),
    });

    exe.root_module.addIncludePath(b.path("vendor/clay"));
    exe.root_module.addCSourceFile(.{ .file = b.path("vendor/clay/clay.c"), .flags = &.{"-std=c99"} });
    exe.root_module.linkSystemLibrary("m", .{});
    b.installArtifact(exe);

    // CEF loads runtime data and helper libraries beside the executable.
    for ([_][]const u8{ "Release", "Resources" }) |directory| {
        const runtime_files = b.addInstallDirectory(.{
            .source_dir = .{ .cwd_relative = b.pathJoin(&.{ cef_root, directory }) },
            .install_dir = .bin,
            .install_subdir = "",
        });
        b.getInstallStep().dependOn(&runtime_files.step);
    }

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
    const bundle_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("build/bundle.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(bundle_tests).step);
}
