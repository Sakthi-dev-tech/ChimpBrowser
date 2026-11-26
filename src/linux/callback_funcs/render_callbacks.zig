const Client = @import("../../core/constants.zig").Client;

pub fn resize_browser(client: *Client, width: c_int, height: c_int) void {
    if (width <= 0 or height <= 0) return;
    if (client.view_width == width and client.view_height == height) return;

    client.view_width = width;
    client.view_height = height;

    if (client.browser) |browser| {
        const host = browser.get_host.?(browser);
        defer _ = host.*.base.release.?(&host.*.base);

        host.*.was_resized.?(host);
    }
}

pub fn close_requested(client: *Client) void {
    if (client.browser) |browser| {
        const host = browser.get_host.?(browser);
        defer _ = host.*.base.release.?(&host.*.base);

        host.*.close_browser.?(host, 0);
    } else if (client.browser_creation_pending) {
        client.close_when_created = true;
    }
}
