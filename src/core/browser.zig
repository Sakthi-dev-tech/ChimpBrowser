const cef = @import("cef");

pub fn execute_process(args: *const cef.cef_main_args_t) ?u8 {
    const exit_code = cef.cef_execute_process(args, null, null);

    if (exit_code >= 0) {
        return @intCast(exit_code);
    }

    return null;
}
