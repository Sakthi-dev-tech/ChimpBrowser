const std = @import("std");
const cef = @import("cef");

pub const _my_app_t = struct { app: cef.cef_app_t, ref_count: std.atomic.Value(u32) };
