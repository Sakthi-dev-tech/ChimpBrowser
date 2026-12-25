#import <Cocoa/Cocoa.h>
#include <string_view>
#include "include/cef_application_mac.h"
#include "include/cef_sandbox_mac.h"
#include "include/wrapper/cef_library_loader.h"

@interface ChimpApplication : NSApplication <CefAppProtocol>
@property(nonatomic, getter=isHandlingSendEvent) BOOL handlingSendEvent;
@end

@implementation ChimpApplication
- (void)sendEvent:(NSEvent*)event {
    CefScopedSendingEvent sending;
    [super sendEvent:event];
}
@end

extern "C" void chimp_focus_window(void *handle) {
    [[(NSView *)handle window] makeKeyWindow];
}

extern "C" bool chimp_init_macos(int argc, char **argv) {
    // Keep the sandbox alive until after the framework unloads at process exit.
    static CefScopedSandboxContext sandbox;
    static CefScopedLibraryLoader loader;
    if (std::string_view(getprogname()).starts_with("ChimpBrowser Helper")) {
        return sandbox.Initialize(argc, argv) && loader.LoadInHelper();
    }
    if (!loader.LoadInMain()) return false;
    [ChimpApplication sharedApplication];
    return true;
}
