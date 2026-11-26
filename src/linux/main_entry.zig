const std = @import("std");
const sdl = @import("sdl");
const cef = @import("cef");

const Browser = @import("../core/cef/browser.zig");
const Client = @import("../core/constants.zig").Client;
const Render = @import("callback_funcs/render_callbacks.zig");
const Input = @import("callback_funcs/input_callbacks.zig");
const Ui = @import("screens/ui.zig").Ui;

const State = struct {
    dirty: bool = true,
    closed: bool = false,
};

fn redraw(context: ?*anyopaque) void {
    const state: *State = @ptrCast(@alignCast(context.?));
    state.dirty = true;
}

fn closed(context: ?*anyopaque) void {
    const state: *State = @ptrCast(@alignCast(context.?));
    state.closed = true;
}

pub fn run(client: *Client) !void {
    if (!sdl.SDL_Init(sdl.SDL_INIT_VIDEO)) return error.SdlInitFailed;
    defer sdl.SDL_Quit();

    const window = sdl.SDL_CreateWindow("Chimp Browser", 600, 400, sdl.SDL_WINDOW_RESIZABLE) orelse return error.WindowCreationFailed;
    defer sdl.SDL_DestroyWindow(window);

    const renderer = sdl.SDL_CreateRenderer(window, null) orelse return error.RendererCreationFailed;
    defer sdl.SDL_DestroyRenderer(renderer);

    var screen = try Ui.init(renderer);
    defer screen.deinit();

    _ = sdl.SDL_StartTextInput(window);
    defer _ = sdl.SDL_StopTextInput(window);

    var state = State{};
    client.redraw_context = &state;
    client.request_redraw = redraw;
    client.browser_closed_context = &state;
    client.browser_closed = closed;
    defer {
        client.redraw_context = null;
        client.request_redraw = null;
        client.browser_closed_context = null;
        client.browser_closed = null;
    }

    Render.resize_browser(client, 600, 400);
    client.browser_creation_pending = true;
    client.close_when_created = false;
    Browser.create_browser(&client.client) catch |err| {
        client.browser_creation_pending = false;
        return err;
    };

    var texture: ?*sdl.SDL_Texture = null;
    defer if (texture) |value| sdl.SDL_DestroyTexture(value);
    var texture_width: c_int = 0;
    var texture_height: c_int = 0;
    var failure: ?anyerror = null;
    var pill_buttons: u32 = 0;

    while (!state.closed) {
        cef.cef_do_message_loop_work();

        var event: sdl.SDL_Event = undefined;
        while (sdl.SDL_PollEvent(&event)) {
            switch (event.type) {
                sdl.SDL_EVENT_QUIT, sdl.SDL_EVENT_WINDOW_CLOSE_REQUESTED => Render.close_requested(client),
                sdl.SDL_EVENT_WINDOW_RESIZED => Render.resize_browser(client, event.window.data1, event.window.data2),
                sdl.SDL_EVENT_MOUSE_BUTTON_DOWN, sdl.SDL_EVENT_MOUSE_BUTTON_UP => {
                    const mask = @as(u32, 1) << @as(u5, @intCast(@min(event.button.button, 31)));
                    if (event.type == sdl.SDL_EVENT_MOUSE_BUTTON_DOWN and screen.contains(event.button.x, event.button.y)) {
                        pill_buttons |= mask;
                    } else if (event.type == sdl.SDL_EVENT_MOUSE_BUTTON_UP and pill_buttons & mask != 0) {
                        pill_buttons &= ~mask;
                    } else Input.forward(client, &event);
                },
                sdl.SDL_EVENT_MOUSE_WHEEL => {
                    if (!screen.contains(event.wheel.mouse_x, event.wheel.mouse_y)) Input.forward(client, &event);
                },
                else => Input.forward(client, &event),
            }
        }

        if (state.closed) break;
        if (failure != null) {
            sdl.SDL_Delay(10);
            continue;
        }

        draw(renderer, client, &state, &screen, &texture, &texture_width, &texture_height) catch |err| {
            std.debug.print("SDL render failed: {s}\n", .{sdl.SDL_GetError()});
            failure = err;
            Render.close_requested(client);
        };

        sdl.SDL_Delay(10);
    }

    if (failure) |err| return err;
}

fn draw(renderer: *sdl.SDL_Renderer, client: *Client, state: *State, screen: *Ui, texture: *?*sdl.SDL_Texture, width: *c_int, height: *c_int) !void {
    if (state.dirty and client.pixels.len > 0) {
        if (texture.* == null or width.* != client.pixel_width or height.* != client.pixel_height) {
            if (texture.*) |old| sdl.SDL_DestroyTexture(old);
            texture.* = sdl.SDL_CreateTexture(renderer, sdl.SDL_PIXELFORMAT_BGRA32, sdl.SDL_TEXTUREACCESS_STREAMING, client.pixel_width, client.pixel_height);
            if (texture.* == null) return error.TextureCreationFailed;

            width.* = client.pixel_width;
            height.* = client.pixel_height;
        }

        if (!sdl.SDL_UpdateTexture(texture.*, null, client.pixels.ptr, client.pixel_width * 4)) return error.TextureUploadFailed;
        state.dirty = false;
    }

    _ = sdl.SDL_SetRenderDrawColor(renderer, 30, 30, 30, 255);
    if (!sdl.SDL_RenderClear(renderer)) return error.RenderFailed;

    if (texture.*) |value| {
        if (!sdl.SDL_RenderTexture(renderer, value, null, null)) return error.RenderFailed;
    }

    try screen.draw(renderer, client.view_width, client.view_height);
    if (!sdl.SDL_RenderPresent(renderer)) return error.RenderFailed;
}

test {
    _ = Input;
    _ = @import("screens/ui.zig");
}
