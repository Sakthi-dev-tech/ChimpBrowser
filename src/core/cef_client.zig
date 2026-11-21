const std = @import("std");
const cef = @import("cef");

const Client = @import("constants.zig")._my_client_t;

/// Returns pointer to a custom Client struct
pub fn create_client(allocator: std.mem.Allocator) !*Client {
    const client = try allocator.create(Client);   
    
    client.* = .{
        .client = std.mem.zeroes(cef.cef_client_t),
        .ref_count = std.atomic.Value(u32).init(1),
        .allocator = allocator
    
    };

    client.client.base = .{
        .size = @sizeOf(cef.cef_client_t),
        .add_ref = add_ref,
        .release = release,
        .has_one_ref = has_one_ref,
        .has_at_least_one_ref = has_at_least_one_ref,
    };

    return client;
}

fn owner(base: [*c]cef.cef_base_ref_counted_t) *Client {
    const base_ptr: *cef.cef_base_ref_counted_t = base;
    const client: *cef.cef_client_t = @fieldParentPtr("base", base_ptr);
    return @fieldParentPtr("client", client);
}

fn add_ref(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) void {
    _ = owner(base).ref_count.fetchAdd(1, .monotonic);
}

fn release(base: [*c]cef.cef_base_ref_counted_t) callconv(.c) c_int {
    const client = owner(base);
    if (client.ref_count.fetchSub(1, .acq_rel) == 1) {
        const allocator = client.allocator;
        allocator.destroy(client);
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
