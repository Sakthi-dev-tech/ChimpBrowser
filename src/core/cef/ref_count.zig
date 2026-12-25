//! Generates atomic CEF reference-counting callbacks with optional owner cleanup.

const std = @import("std");
const cef = @import("cef");
const assert = std.debug.assert;

/// Add a reference so we retain the object pointed to by the provided pointer
pub fn retainRef(ptr: anytype) void {
    const base: *cef.cef_base_ref_counted_t = @ptrCast(ptr);
    base.add_ref.?(base);
}

/// Release the object pointed to by the provided pointer
pub fn releaseRef(ptr: anytype) void {
    const base: *cef.cef_base_ref_counted_t = @ptrCast(ptr);
    _ = base.release.?(base);
}

/// Generates CEF `cef_base_ref_counted_t` callbacks for `field_name` inside `Owner`.
/// `Owner` must provide `ref_count: std.atomic.Value(u32)` and `allocator: std.mem.Allocator`.
pub fn RefCounted(
    comptime Owner: type,
    comptime field_name: []const u8,
    comptime deinit_fn: ?*const fn (*Owner) void,
) type {
    const FieldType = @FieldType(Owner, field_name);

    return struct {
        pub fn getOwner(ptr: [*c]FieldType) *Owner {
            const field_ptr: *FieldType = ptr;
            return @fieldParentPtr(field_name, field_ptr);
        }

        pub fn fromBase(base: [*c]cef.cef_base_ref_counted_t) *Owner {
            // CEF embeds the reference-counted base first, even for nested Views delegates.
            return getOwner(@ptrCast(base));
        }

        pub fn initBase() cef.cef_base_ref_counted_t {
            return .{
                .size = @sizeOf(FieldType),
                .add_ref = addRef,
                .release = release,
                .has_one_ref = hasOneRef,
                .has_at_least_one_ref = hasAtLeastOneRef,
            };
        }

        fn addRef(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) void {
            const previous = fromBase(base).ref_count.fetchAdd(1, .monotonic);
            assert(previous > 0 and previous < std.math.maxInt(u32));
        }

        fn release(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
            const self = fromBase(base);
            const previous = self.ref_count.fetchSub(1, .acq_rel);
            assert(previous > 0);

            if (previous == 1) {
                const allocator = self.allocator;
                if (deinit_fn) |deinit| deinit(self);
                allocator.destroy(self);
                return 1;
            }

            return 0;
        }

        fn hasOneRef(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
            return @intFromBool(fromBase(base).ref_count.load(.acquire) == 1);
        }

        fn hasAtLeastOneRef(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
            return @intFromBool(fromBase(base).ref_count.load(.acquire) >= 1);
        }
    };
}
