const std = @import("std");
const sdl = @import("sdl");
const clay = @import("clay");
const fc = @import("fontconfig");
const Pill = @import("pill.zig");

pub const Ui = struct {
    arena: []u8,
    engine: *sdl.TTF_TextEngine,
    fonts: [4]?*sdl.TTF_Font = @splat(null),
    texts: [9]?*sdl.TTF_Text = @splat(null),
    url_width: f32 = -1,
    pill: clay.Clay_BoundingBox = std.mem.zeroes(clay.Clay_BoundingBox),

    pub fn init(renderer: *sdl.SDL_Renderer) !Ui {
        if (!sdl.TTF_Init()) return error.FontInitFailed;
        errdefer sdl.TTF_Quit();

        const memory = try std.heap.page_allocator.alloc(u8, clay.Clay_MinMemorySize());
        errdefer std.heap.page_allocator.free(memory);
        _ = clay.Clay_Initialize(clay.Clay_CreateArenaWithCapacityAndMemory(memory.len, memory.ptr), .{ .width = 600, .height = 400 }, .{ .errorHandlerFunction = layoutError, .userData = null });
        errdefer clay.Clay_SetCurrentContext(null);

        const engine = sdl.TTF_CreateRendererTextEngine(renderer) orelse return error.TextEngineFailed;
        var self = Ui{ .arena = memory, .engine = engine };
        errdefer self.releaseText();

        self.fonts[0] = try openFont("monospace:weight=demibold", 12);
        self.fonts[1] = try openFont("sans-serif:weight=medium", 13);
        self.fonts[2] = try openFont("sans-serif", 13);

        for ("NORMAL", 0..) |letter, i| {
            const value = [1]u8{letter};
            self.texts[i] = sdl.TTF_CreateText(engine, self.fonts[0], &value, 1) orelse return error.TextCreationFailed;
            try textColor(self.texts[i], Pill.rgba(167, 196, 181, 255));
        }

        self.texts[6] = sdl.TTF_CreateText(engine, self.fonts[1], "fieldnotes.design", 0) orelse return error.TextCreationFailed;
        self.texts[7] = sdl.TTF_CreateText(engine, self.fonts[2], "/journal/attention", 0) orelse return error.TextCreationFailed;
        self.fonts[3] = try openFont("sans-serif:weight=medium", 12);
        self.texts[8] = sdl.TTF_CreateText(engine, self.fonts[3], "1", 0) orelse return error.TextCreationFailed;
        try textColor(self.texts[6], Pill.foreground);
        try textColor(self.texts[7], Pill.rgba(157, 157, 156, 255));
        try textColor(self.texts[8], Pill.foreground);

        return self;
    }

    fn releaseText(self: *Ui) void {
        for (self.texts) |text| if (text) |value| sdl.TTF_DestroyText(value);
        for (self.fonts) |font| if (font) |value| sdl.TTF_CloseFont(value);
        sdl.TTF_DestroyRendererTextEngine(self.engine);
    }

    pub fn deinit(self: *Ui) void {
        self.releaseText();
        sdl.TTF_Quit();
        clay.Clay_SetCurrentContext(null);
        std.heap.page_allocator.free(self.arena);
    }

    pub fn contains(self: *const Ui, x: f32, y: f32) bool {
        return x >= self.pill.x and y >= self.pill.y and x < self.pill.x + self.pill.width and y < self.pill.y + self.pill.height;
    }

    pub fn draw(self: *Ui, renderer: *sdl.SDL_Renderer, width: c_int, height: c_int) !void {
        if (width <= 0 or height <= 0) return;

        var commands = Pill.layout(width, height);
        self.pill = bounds("pill");
        if (!sdl.SDL_SetRenderDrawBlendMode(renderer, sdl.SDL_BLENDMODE_BLEND)) return error.UiBlendFailed;

        // Layered translucent geometry approximates the original CSS shadow.
        var spread: f32 = 16;
        while (spread > 0) : (spread -= 1) {
            try rounded(renderer, .{ .x = self.pill.x - spread / 2, .y = self.pill.y + 6 - spread / 2, .width = self.pill.width + spread, .height = 40 + spread }, 20 + spread / 2, Pill.rgba(0, 0, 0, 3), 0);
        }

        var i: c_int = 0;
        while (i < commands.length) : (i += 1) {
            const command = clay.Clay_RenderCommandArray_Get(&commands, i).*;
            if (command.commandType != clay.CLAY_RENDER_COMMAND_TYPE_RECTANGLE) continue;

            const data = command.renderData.rectangle;
            try rounded(renderer, command.boundingBox, data.cornerRadius.topLeft, data.backgroundColor, 0);
        }

        const mode = bounds("mode");
        var mode_width: f32 = 5 * 1.2;
        for (self.texts[0..6]) |text| mode_width += (try textSize(text)).x;
        var x = mode.x + (mode.width - mode_width) / 2;
        for (self.texts[0..6]) |text| {
            const size = try textSize(text);
            try drawText(text, x, mode.y + (mode.height - size.y) / 2);
            x += size.x + 1.2;
        }

        const lock = bounds("lock");
        const ink = Pill.rgba(177, 177, 174, 255);
        try rounded(renderer, .{ .x = lock.x + 4.25, .y = lock.y + 2.25, .width = 7.5, .height = 9 }, 3.75, ink, 1.5);
        try rounded(renderer, .{ .x = lock.x + 3, .y = lock.y + 6, .width = 10, .height = 8 }, 1.5, Pill.background, 0);
        try rounded(renderer, .{ .x = lock.x + 3, .y = lock.y + 6, .width = 10, .height = 8 }, 1.5, ink, 1.5);

        const url = bounds("url");
        if (url.width != self.url_width) {
            try fitText(self.texts[6], "fieldnotes.design", url.width);
            const domain = try textSize(self.texts[6]);
            try fitText(self.texts[7], "/journal/attention", @max(0, url.width - domain.x));
            self.url_width = url.width;
        }

        const clip = sdl.SDL_Rect{ .x = @intFromFloat(url.x), .y = @intFromFloat(url.y), .w = @intFromFloat(url.width), .h = @intFromFloat(url.height) };
        if (!sdl.SDL_SetRenderClipRect(renderer, &clip)) return error.UiClipFailed;
        defer _ = sdl.SDL_SetRenderClipRect(renderer, null);
        const domain = try textSize(self.texts[6]);
        const path = try textSize(self.texts[7]);
        try drawText(self.texts[6], url.x, url.y + (url.height - domain.y) / 2);
        try drawText(self.texts[7], url.x + domain.x, url.y + (url.height - path.y) / 2);
        if (!sdl.SDL_SetRenderClipRect(renderer, null)) return error.UiClipFailed;

        const tabs = bounds("tabs");
        try rounded(renderer, tabs, 5, Pill.rgba(236, 236, 235, 255), 1.5);
        const tab_size = try textSize(self.texts[8]);
        try drawText(self.texts[8], tabs.x + (tabs.width - tab_size.x) / 2, tabs.y + (tabs.height - tab_size.y) / 2);
        try rounded(renderer, self.pill, 20, Pill.rgba(255, 255, 255, 46), 1);
    }
};

fn openFont(pattern: [:0]const u8, size: f32) !*sdl.TTF_Font {
    const filename = if (std.mem.startsWith(u8, pattern, "monospace")) "mono.ttf" else if (std.mem.indexOf(u8, pattern, "medium") != null) "medium.ttf" else "regular.ttf";
    const base = sdl.SDL_GetBasePath();
    if (base != null) {
        var buffer: [4096]u8 = undefined;
        const path = try std.fmt.bufPrintSentinel(&buffer, "{s}fonts/{s}", .{ std.mem.span(base), filename }, 0);
        if (sdl.TTF_OpenFont(path.ptr, size)) |font| return font;
    }

    // Build-cache tests do not have packaged assets; use installed fonts there.
    const request = fc.FcNameParse(pattern.ptr) orelse return error.FontMatchFailed;
    defer fc.FcPatternDestroy(request);
    _ = fc.FcConfigSubstitute(null, request, fc.FcMatchPattern);
    fc.FcDefaultSubstitute(request);

    var result: fc.FcResult = undefined;
    const match = fc.FcFontMatch(null, request, &result) orelse return error.FontMatchFailed;
    defer fc.FcPatternDestroy(match);
    var path: [*c]fc.FcChar8 = null;
    if (fc.FcPatternGetString(match, fc.FC_FILE, 0, &path) != fc.FcResultMatch) return error.FontMatchFailed;

    return sdl.TTF_OpenFont(path, size) orelse error.FontOpenFailed;
}

fn textColor(text: ?*sdl.TTF_Text, ink: clay.Clay_Color) !void {
    if (!sdl.TTF_SetTextColor(text, @intFromFloat(ink.r), @intFromFloat(ink.g), @intFromFloat(ink.b), @intFromFloat(ink.a))) return error.TextColorFailed;
}

fn textSize(text: ?*sdl.TTF_Text) !sdl.SDL_FPoint {
    var width: c_int = 0;
    var height: c_int = 0;
    if (!sdl.TTF_GetTextSize(text, &width, &height)) return error.TextMeasureFailed;
    return .{ .x = @floatFromInt(width), .y = @floatFromInt(height) };
}

fn drawText(text: ?*sdl.TTF_Text, x: f32, y: f32) !void {
    if (!sdl.TTF_DrawRendererText(text, x, y)) return error.TextDrawFailed;
}

fn fitText(text: ?*sdl.TTF_Text, value: []const u8, width: f32) !void {
    if (!sdl.TTF_SetTextString(text, value.ptr, value.len)) return error.TextUpdateFailed;
    if ((try textSize(text)).x <= width) return;

    var buffer: [128]u8 = undefined;
    if (value.len + 3 > buffer.len) return error.LabelTooLong;
    var length = value.len;
    while (length > 0) {
        length -= 1;
        // Never truncate inside a UTF-8 codepoint.
        if (length > 0 and value[length] & 0xc0 == 0x80) continue;
        @memcpy(buffer[0..length], value[0..length]);
        @memcpy(buffer[length..][0..3], "…");
        if (!sdl.TTF_SetTextString(text, &buffer, length + 3)) return error.TextUpdateFailed;
        if ((try textSize(text)).x <= width) return;
    }

    if (!sdl.TTF_SetTextString(text, "", 0)) return error.TextUpdateFailed;
}

fn bounds(name: []const u8) clay.Clay_BoundingBox {
    return clay.Clay_GetElementData(Pill.id(name)).boundingBox;
}

fn layoutError(data: clay.Clay_ErrorData) callconv(.c) void {
    std.debug.print("Clay: {s}\n", .{data.errorText.chars[0..@intCast(data.errorText.length)]});
}

// Rounded fills and outlines are triangle meshes submitted directly to SDL.
fn rounded(renderer: *sdl.SDL_Renderer, box: clay.Clay_BoundingBox, corner: f32, ink: clay.Clay_Color, stroke: f32) !void {
    if (box.width <= 0 or box.height <= 0 or ink.a == 0) return;
    const r = @max(0, @min(corner, @min(box.width, box.height) / 2));
    const color = sdl.SDL_FColor{ .r = ink.r / 255, .g = ink.g / 255, .b = ink.b / 255, .a = ink.a / 255 };
    var vertices: [72]sdl.SDL_Vertex = undefined;
    var indices: [216]c_int = undefined;

    for (0..36) |i| {
        const quadrant = i / 9;
        const angle = (@as(f32, @floatFromInt(quadrant)) + @as(f32, @floatFromInt(i % 9)) / 8) * (std.math.pi / 2.0);
        const cx = if (quadrant == 0 or quadrant == 3) box.x + box.width - r else box.x + r;
        const cy = if (quadrant < 2) box.y + box.height - r else box.y + r;
        const dx = @cos(angle);
        const dy = @sin(angle);
        vertices[i] = .{ .position = .{ .x = cx + r * dx, .y = cy + r * dy }, .color = color, .tex_coord = .{ .x = 0, .y = 0 } };
        vertices[i + 36] = .{ .position = if (stroke > 0) .{ .x = cx + @max(0, r - stroke) * dx, .y = cy + @max(0, r - stroke) * dy } else .{ .x = box.x + box.width / 2, .y = box.y + box.height / 2 }, .color = color, .tex_coord = .{ .x = 0, .y = 0 } };
        const next: c_int = @intCast((i + 1) % 36);
        const current: c_int = @intCast(i);
        indices[i * 6 ..][0..6].* = .{ current, next, current + 36, next, next + 36, current + 36 };
    }

    if (!sdl.SDL_RenderGeometry(renderer, null, &vertices, vertices.len, &indices, indices.len)) return error.UiGeometryFailed;

    // Fade the outer pixel so rounded edges stay smooth without a CPU rasterizer.
    for (0..36) |i| {
        const quadrant = i / 9;
        const angle = (@as(f32, @floatFromInt(quadrant)) + @as(f32, @floatFromInt(i % 9)) / 8) * (std.math.pi / 2.0);
        vertices[i + 36] = vertices[i];
        vertices[i + 36].position.x += @cos(angle) * 0.75;
        vertices[i + 36].position.y += @sin(angle) * 0.75;
        vertices[i + 36].color.a = 0;
    }

    if (!sdl.SDL_RenderGeometry(renderer, null, &vertices, vertices.len, &indices, indices.len)) return error.UiGeometryFailed;
}

test "pill preserves original placement, sizing and narrow window margins" {
    const memory = try std.testing.allocator.alloc(u8, clay.Clay_MinMemorySize());
    defer std.testing.allocator.free(memory);
    _ = clay.Clay_Initialize(clay.Clay_CreateArenaWithCapacityAndMemory(memory.len, memory.ptr), .{ .width = 600, .height = 400 }, .{ .errorHandlerFunction = layoutError, .userData = null });
    defer clay.Clay_SetCurrentContext(null);

    _ = Pill.layout(600, 400);
    const pill = bounds("pill");
    try std.testing.expectEqual(@as(f32, 50), pill.x);
    try std.testing.expectEqual(@as(f32, 325), pill.y);
    try std.testing.expectEqual(@as(f32, 500), pill.width);
    try std.testing.expectEqual(@as(f32, 40), pill.height);

    _ = Pill.layout(320, 400);
    const small = bounds("pill");
    try std.testing.expectEqual(@as(f32, 24), small.x);
    try std.testing.expectEqual(@as(f32, 272), small.width);
}

test "SDL text engine draws the pill and fits Unicode labels" {
    if (!sdl.SDL_Init(0)) return error.SdlInitFailed;
    defer sdl.SDL_Quit();

    const surface = sdl.SDL_CreateSurface(600, 400, sdl.SDL_PIXELFORMAT_RGBA32) orelse return error.SurfaceFailed;
    defer sdl.SDL_DestroySurface(surface);
    const renderer = sdl.SDL_CreateSoftwareRenderer(surface) orelse return error.RendererFailed;
    defer sdl.SDL_DestroyRenderer(renderer);

    var screen = try Ui.init(renderer);
    defer screen.deinit();
    try screen.draw(renderer, 600, 400);
    try std.testing.expect(screen.contains(60, 330));
    try std.testing.expect(!screen.contains(10, 330));

    try screen.draw(renderer, 320, 400);
    const address = bounds("url");
    const domain = try textSize(screen.texts[6]);
    const path = try textSize(screen.texts[7]);
    try std.testing.expect(domain.x + path.x <= address.width);

    try fitText(screen.texts[7], "é漢字/example", 30);
    try std.testing.expect((try textSize(screen.texts[7])).x <= 30);
    try fitText(screen.texts[7], "example", 0);
    try std.testing.expectEqual(@as(f32, 0), (try textSize(screen.texts[7])).x);
}
