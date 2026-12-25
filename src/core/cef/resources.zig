//! Serve only the pill's embedded files. No filesystem or network fallback.

const std = @import("std");
const cef = @import("cef");

const Client = @import("../constants.zig").Client;
const refs = @import("ref_count.zig");
const release = refs.releaseRef;
const utf16 = std.unicode.utf8ToUtf16LeStringLiteral;

const scheme = "chimp";
const origin = scheme ++ "://ui/";
const index = "index.html";
pub const document_url = origin ++ index;

const Asset = struct {
    url: []const u16,
    mime: []const u16,
    bytes: []const u8,

    fn file(comptime name: []const u8, comptime mime: []const u8) Asset {
        return .{
            .url = utf16(origin ++ name),
            .mime = utf16(mime),
            .bytes = @embedFile("../../ui/" ++ name),
        };
    }
};

const assets = [_]Asset{
    Asset.file(index, "text/html"),
    Asset.file("style.css", "text/css"),
    Asset.file("main.js", "text/javascript"),
};

pub fn is_document(url: *const cef.cef_string_t) bool {
    return std.mem.eql(u16, url.str[0..url.length], utf16(document_url));
}

fn lookup(url: []const u16) ?*const Asset {
    for (&assets) |*asset| {
        if (std.mem.eql(u16, url, asset.url)) return asset;
    }
    return null;
}

// CEF borrows these immutable strings only for the duration of the call.
fn borrowed(text: []const u16) cef.cef_string_t {
    return .{ .str = @constCast(text.ptr), .length = text.len, .dtor = null };
}

pub fn register(_: [*c]cef.cef_app_t, registrar: [*c]cef.cef_scheme_registrar_t) callconv(.c) void {
    const options = cef.CEF_SCHEME_OPTION_STANDARD | cef.CEF_SCHEME_OPTION_SECURE | cef.CEF_SCHEME_OPTION_DISPLAY_ISOLATED;
    if (registrar.*.add_custom_scheme.?(registrar, &borrowed(utf16(scheme)), options) == 0)
        std.log.err("Could not register the chimp scheme", .{});
}

const RequestRef = refs.RefCounted(Client, "pill_requests", null);
const ResourcesRef = refs.RefCounted(Client, "pill_resources", null);

pub fn install(client: *Client) void {
    client.pill_requests.get_resource_request_handler = handle_request;
    client.pill_resources.base = ResourcesRef.initBase();
    client.pill_resources.get_resource_handler = serve;
}

fn handle_request(
    self: [*c]cef.cef_request_handler_t,
    browser: [*c]cef.cef_browser_t,
    frame: [*c]cef.cef_frame_t,
    request: [*c]cef.cef_request_t,
    _: c_int,
    _: c_int,
    _: [*c]const cef.cef_string_t,
    disable_default: [*c]c_int,
) callconv(.c) [*c]cef.cef_resource_request_handler_t {
    defer release(browser);
    defer release(frame);
    defer release(request);

    disable_default.* = 1;
    const handler = &RequestRef.getOwner(self).pill_resources;
    refs.retainRef(handler);
    return handler;
}

fn serve(
    self: [*c]cef.cef_resource_request_handler_t,
    browser: [*c]cef.cef_browser_t,
    frame: [*c]cef.cef_frame_t,
    request: [*c]cef.cef_request_t,
) callconv(.c) [*c]cef.cef_resource_handler_t {
    defer release(browser);
    defer release(frame);
    defer release(request);

    const url = request.*.get_url.?(request) orelse return null;
    defer cef.cef_string_userfree_utf16_free(url);

    const asset = lookup(url.*.str[0..url.*.length]) orelse return null;
    const client = ResourcesRef.getOwner(self);
    return Response.create(client.allocator, asset) catch null;
}

// Each concurrent request needs its own read position, not a copy of the file.
const Response = struct {
    handler: cef.cef_resource_handler_t,
    ref_count: std.atomic.Value(u32) = .init(1),
    allocator: std.mem.Allocator,
    asset: *const Asset,
    offset: usize = 0,

    const Ref = refs.RefCounted(Response, "handler", null);

    fn create(allocator: std.mem.Allocator, asset: *const Asset) !*cef.cef_resource_handler_t {
        const response = try allocator.create(Response);
        response.* = .{
            .allocator = allocator,
            .asset = asset,
            .handler = std.mem.zeroes(cef.cef_resource_handler_t),
        };

        response.handler.base = Ref.initBase();
        response.handler.open = open;
        response.handler.get_response_headers = headers;
        response.handler.read = read;
        return &response.handler;
    }

    fn open(
        _: [*c]cef.cef_resource_handler_t,
        request: [*c]cef.cef_request_t,
        handle: [*c]c_int,
        callback: [*c]cef.cef_callback_t,
    ) callconv(.c) c_int {
        defer release(request);
        defer release(callback);

        handle.* = 1;
        return 1;
    }

    fn headers(
        self: [*c]cef.cef_resource_handler_t,
        response: [*c]cef.cef_response_t,
        length: [*c]i64,
        _: [*c]cef.cef_string_t,
    ) callconv(.c) void {
        defer release(response);
        const asset = Ref.getOwner(self).asset;

        response.*.set_status.?(response, 200);
        response.*.set_mime_type.?(response, &borrowed(asset.mime));
        length.* = @intCast(asset.bytes.len);
    }

    fn read(
        self: [*c]cef.cef_resource_handler_t,
        out: ?*anyopaque,
        capacity: c_int,
        count: [*c]c_int,
        callback: [*c]cef.cef_resource_read_callback_t,
    ) callconv(.c) c_int {
        defer release(callback);
        const response = Ref.getOwner(self);
        const remaining = response.asset.bytes[response.offset..];
        const available: usize = @intCast(capacity);
        const n = @min(remaining.len, available);

        const buffer: [*]u8 = @ptrCast(out.?);
        @memcpy(buffer[0..n], remaining[0..n]);
        response.offset += n;
        count.* = @intCast(n);
        return @intFromBool(n != 0);
    }
};

test "only the exact UI document is trusted; assets are allowlisted" {
    try std.testing.expect(is_document(&borrowed(utf16("chimp://ui/index.html"))));
    try std.testing.expect(!is_document(&borrowed(utf16("chimp://ui/main.js"))));

    for (assets) |asset| {
        try std.testing.expect(lookup(asset.url).?.bytes.len > 0);
    }

    try std.testing.expect(lookup(utf16("chimp://other/index.html")) == null);
    try std.testing.expect(lookup(utf16("chimp://ui/../index.html")) == null);
    try std.testing.expect(lookup(utf16("chimp://ui/index.html?other")) == null);
}
