//! Build the shared GTK browser and install the platform's CEF runtime.
const std = @import("std");
const Translator = @import("translate_c").Translator;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const translate_c = b.dependency("translate_c", .{});
    const mac = target.result.os.tag == .macos;
    const root = cefRoot(b, target.result);

    const cef: Translator = .init(translate_c, .{
        .c_source_file = b.path("bindings/cef.h"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_system_libs = if (mac) &.{} else &.{.{ .name = "cef", .options = .{ .use_pkg_config = .no } }},
    });
    cef.addIncludePath(root);

    const ui: Translator = .init(translate_c, .{
        .c_source_file = b.path("bindings/libadwaita.h"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_system_libs = &.{.{ .name = "libadwaita-1", .options = .{ .use_pkg_config = .yes } }},
    });
    const exe = b.addExecutable(.{
        .name = "ChimpBrowser",
        .use_llvm = true,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "cef", .module = cef.mod },
                .{ .name = "adw", .module = ui.mod },
            },
        }),
    });

    var run: *std.Build.Step.Run = undefined;
    if (mac) {
        cef.addIncludePath(b.path("bindings/macos"));
        run = installMacApp(b, exe, root);
    } else {
        cef.mod.addLibraryPath(root.path(b, "Release"));
        cef.mod.addRPathSpecial("$ORIGIN");
        b.installArtifact(exe);
        for ([_][]const u8{ "Release", "Resources" }) |dir| {
            b.installDirectory(.{ .source_dir = root.path(b, dir), .install_dir = .bin, .install_subdir = "" });
        }
        run = b.addRunArtifact(exe);
    }
    run.step.dependOn(b.getInstallStep());
    b.step("run", "Run the app").dependOn(&run.step);
}

fn cefRoot(b: *std.Build, target: std.Target) std.Build.LazyPath {
    const cache = b.graph.environ_map.get("CHIMP_CEF_CACHE") orelse b.pathJoin(&.{
        b.graph.environ_map.get("HOME") orelse @panic("HOME is not set"),
        ".local/state/ChimpBrowser/cef",
    });
    const platform: []const u8 = switch (target.os.tag) {
        .linux => "linux64",
        .macos => switch (target.cpu.arch) {
            .aarch64 => "macosarm64",
            .x86_64 => "macosx64",
            else => @panic("Unsupported Mac architecture"),
        },
        else => @panic("Unsupported platform"),
    };
    const folder = b.fmt("cef_binary_156.0.30+g6028375+chromium-156.0.8078.96_{s}_minimal", .{platform});
    const root = b.pathJoin(&.{ cache, folder });
    const dir = std.Io.Dir.openDirAbsolute(b.graph.io, root, .{}) catch @panic("CEF directory is missing or inaccessible");
    dir.close(b.graph.io);
    return .{ .cwd_relative = root };
}

fn installMacApp(b: *std.Build, exe: *std.Build.Step.Compile, root: std.Build.LazyPath) *std.Build.Step.Run {
    const mod = exe.root_module;
    mod.link_libcpp = true;
    mod.linkFramework("Cocoa", .{});
    mod.addIncludePath(root);
    mod.addCSourceFiles(.{
        .root = root.path(b, "libcef_dll/wrapper"),
        .files = &.{ "libcef_dll_dylib.cc", "cef_scoped_library_loader_mac.mm", "cef_scoped_sandbox_context_mac.mm" },
        .flags = &.{ "-std=c++20", "-DWRAPPING_CEF_SHARED" },
    });
    mod.addCSourceFile(.{ .file = b.path("src/macos/application.mm"), .flags = &.{"-std=c++20"} });

    const bundle = b.addSystemCommand(&.{"/bin/bash"});
    bundle.addFileArg(b.path("scripts/cef/bundle-macos.sh"));
    bundle.addArtifactArg(exe);
    bundle.addDirectoryArg(root.path(b, "Release"));
    const app = bundle.addOutputDirectoryArg("ChimpBrowser.app");
    b.installDirectory(.{ .source_dir = app, .install_dir = .bin, .install_subdir = "ChimpBrowser.app" });
    const run = b.addSystemCommand(&.{"/usr/bin/env"});
    run.addFileArg(app.path(b, "Contents/MacOS/ChimpBrowser"));
    return run;
}
