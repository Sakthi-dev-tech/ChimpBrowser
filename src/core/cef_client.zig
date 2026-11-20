const std = @import("std");
const cef = @import("cef");

const _my_client_t = @import("constants.zig")._my_client_t;

pub fn create_client(allocator: std.mem.Allocator) !*_my_client_t {
    const client = try allocator.create(_my_client_t);   
    
    client.* = .{
        .client = std.mem.zeroes(cef.cef_client_t),
        .ref_count = std.atomic.Value(u32).init(1) 
    };

    client.*.client.base.size = @sizeOf(cef.cef_client_t);

    return client;
}
