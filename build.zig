const std = @import("std");
const Translator = @import("translate_c").Translator;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const translate_c = b.dependency("translate_c", .{});

    // ========================================
    // DECLARE CEF MODULE
    // ========================================
    const cef_root = b.option(
        []const u8,
        "cef-root",
        "Absolute path to the extracted CEF distribution",
    ) orelse @panic("Pass -Dcef-root=/absolute/path/to/cef");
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
    cef.mod.addRPathSpecial("$ORIGIN");

    // ========================================
    // DECLARE LIBADWAITA MODULE 
    // ========================================
    const ui: Translator = .init(translate_c,
        .{ 
            .c_source_file = b.path("bindings/libadwaita.h"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .link_system_libs = &.{.{ 
                .name = "libadwaita-1",
                .options = .{ .use_pkg_config = .yes } 
            }} 
        });

    // ========================================
    // EXECUTABLE
    // ========================================
    const exe = b.addExecutable(.{
        .name = "ChimpBrowser",
        .use_llvm = true,
        .use_lld = true,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{ .{
                .name = "cef",
                .module = cef.mod },
            .{ .name = "adw",
                .module = ui.mod }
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
