// Zig's macOS C translation headers lack the char16_t used by CEF.
#include <stdint.h>

typedef uint_least16_t char16_t;
