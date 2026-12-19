//! Converts UTF-8 text into CEF strings with conversion-failure cleanup.

const std = @import("std");
const cef = @import("cef");

pub fn cef_string_from_utf8(s: []const u8) !cef.cef_string_t {
    var res: cef.cef_string_t = std.mem.zeroes(cef.cef_string_t);
    if (cef.cef_string_utf8_to_utf16(s.ptr, s.len, &res) == 0) {
        cef.cef_string_clear(&res);
        return error.CefStringConversionFailed;
    }

    return res;
}

