#import <AppKit/AppKit.h>

// The existing content view stays the hit target for mouse and keyboard input.
@interface SkateTrackpadResponder : NSResponder
- (instancetype)initWithView:(NSView *)view receive:(void (^)(const char *, NSPoint))receive;
- (void)detach;
@end
