const c = @import("ui");
const std = @import("std");

pub const background = rgba(25, 27, 30, 255);
pub const foreground = rgba(241, 241, 240, 255);

pub fn rgba(r: f32, g: f32, b: f32, a: f32) c.Clay_Color {
    return .{ .r = r, .g = g, .b = b, .a = a };
}

pub fn id(value: []const u8) c.Clay_ElementId {
    return c.Clay_GetElementId(.{ .chars = value.ptr, .length = @intCast(value.len), .isStaticallyAllocated = true });
}

fn fixed(value: f32) c.Clay_SizingAxis {
    return .{ .size = .{ .minMax = .{ .min = value, .max = value } }, .type = c.CLAY__SIZING_TYPE_FIXED };
}

fn open(config: c.Clay_ElementDeclaration) void {
    c.Clay__OpenElement();
    c.Clay__ConfigureOpenElement(config);
}

fn radius(value: f32) c.Clay_CornerRadius {
    return .{ .topLeft = value, .topRight = value, .bottomLeft = value, .bottomRight = value };
}

fn box(name: []const u8, x: f32, y: f32, width: f32, height: f32, color: c.Clay_Color, corner: f32) void {
    var config = std.mem.zeroes(c.Clay_ElementDeclaration);
    config.id = id(name);
    config.layout.sizing = .{ .width = fixed(width), .height = fixed(height) };
    config.backgroundColor = color;
    config.cornerRadius = radius(corner);
    config.floating.attachTo = c.CLAY_ATTACH_TO_ROOT;
    config.floating.offset = .{ .x = x, .y = y };
    config.floating.zIndex = 1;

    open(config);
    c.Clay__CloseElement();
}

pub fn layout(width: c_int, height: c_int) c.Clay_RenderCommandArray {
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);

    c.Clay_SetLayoutDimensions(.{ .width = w, .height = h });
    c.Clay_BeginLayout();

    var root = std.mem.zeroes(c.Clay_ElementDeclaration);
    root.layout.sizing = .{ .width = fixed(w), .height = fixed(h) };
    open(root);

    const pw = @max(0, @min(500, w - 48));
    const x = (w - pw) / 2;
    const y = h - 75;

    box("pill", x, y, pw, 40, background, 20);
    box("mode", x, y, 100, 40, rgba(48, 58, 58, 255), 20);
    box("lock", x + 112, y + 12, 16, 16, rgba(0, 0, 0, 0), 0);
    box("url", x + 140, y + 10, @max(0, pw - 206), 20, rgba(0, 0, 0, 0), 0);
    box("separator", x + pw - 54, y + 10, 1, 20, rgba(255, 255, 255, 51), 0);
    box("tabs", x + pw - 41, y + 8.5, 25, 23, rgba(0, 0, 0, 0), 5);

    c.Clay__CloseElement();
    return c.Clay_EndLayout();
}
