const std = @import("std");
const cef = @import("cef");
const assert = @import("std").debug.assert;

const App = @import("../constants.zig").App;

/// Returns a pointer to an initialised App struct
///
/// *Freeing this will be the caller's responsibility*
pub fn create_app(allocator: std.mem.Allocator) !*App {
    const app = try allocator.create(App);

    app.* = .{
        .app = std.mem.zeroes(cef.cef_app_t),
        .ref_count = std.atomic.Value(u32).init(1),
        .allocator = allocator,
    };

    // Set size and function pointers for app
    app.app.base = .{
        .size = @sizeOf(cef.cef_app_t),
        .add_ref = add_ref,
        .release = release,
        .has_one_ref = has_one_ref,
        .has_at_least_one_ref = has_at_least_one_ref
    };
    
    app.app.on_register_custom_schemes = on_register_custom_schemes;

    return app;
}

// ========================================
// Callback Functions for App 
// ========================================

fn on_register_custom_schemes(
    _: [*c]cef.cef_app_t,
    _: [*c]cef.cef_scheme_registrar_t,
) callconv(.c) void {
    // TODO: Register custom URL schemes.
}

pub fn execute_process(args: *const cef.cef_main_args_t, app: *cef.cef_app_t) ?u8 {
    // CEF consumes a reference passed across the C API boundary.
    app.base.add_ref.?(&app.base);
    const exit_code = cef.cef_execute_process(args, app, null);

    if (exit_code >= 0) {
        return @intCast(exit_code);
    }

    return null;
}

test "execute_process preserves the caller app reference" {
    try std.testing.expect(cef.cef_api_hash(cef.CEF_API_VERSION, 0) != null);
    const app = try create_app(std.testing.allocator);
    defer _ = app.app.base.release.?(&app.app.base);

    var argv = [_][*c]u8{ @constCast(@ptrCast("ChimpBrowser")), null };
    const args: cef.cef_main_args_t = .{ .argc = 1, .argv = &argv };
    try std.testing.expect(execute_process(&args, &app.app) == null);
    try std.testing.expectEqual(@sizeOf(cef.cef_app_t), app.app.base.size);
    try std.testing.expectEqual(@as(u32, 1), app.ref_count.load(.acquire));
}

fn owner(base: [*c]cef.cef_base_ref_counted_t) *App {
   const base_ptr: *cef.cef_base_ref_counted_t = base;
   const app: *cef.cef_app_t = @fieldParentPtr("base", base_ptr);
   return @fieldParentPtr("app", app);
}

fn add_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) void {
   const previous = owner(base).ref_count.fetchAdd(1, .monotonic);
   assert(previous > 0 and previous < std.math.maxInt(u32));
}

fn release(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
   const app = owner(base);
   const previous = app.ref_count.fetchSub(1, .acq_rel);
   assert(previous > 0);
   if (previous == 1) {
       const allocator = app.allocator;
       allocator.destroy(app);
       return 1;
   }

   return 0;
}

fn has_one_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
   return @intFromBool(owner(base).ref_count.load(.acquire) == 1);
}

fn has_at_least_one_ref(
   base: [*c]cef.cef_base_ref_counted_t,
) callconv(.c) c_int {
   return @intFromBool(owner(base).ref_count.load(.acquire) >= 1);
}
