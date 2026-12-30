#import "TrackpadResponder.h"

@implementation SkateTrackpadResponder {
    __weak NSView *_view;
    NSTouchTypeMask _previousTypes;
    BOOL _previousResting;
    id<NSObject, NSCopying> _finger;
    void (^_receive)(const char *, NSPoint);
}

- (instancetype)initWithView:(NSView *)view receive:(void (^)(const char *, NSPoint))receive {
    self = [super init];
    if (self) {
        _view = view;
        _receive = [receive copy];
        _previousTypes = view.allowedTouchTypes;
        _previousResting = view.wantsRestingTouches;
        self.nextResponder = view.nextResponder;
        view.nextResponder = self;
        view.allowedTouchTypes |= NSTouchTypeMaskIndirect;
        // Otherwise a stationary finger can generate a synthetic lift mid-charge.
        view.wantsRestingTouches = YES;
    }
    return self;
}

- (void)detach {
    NSView *view = _view;
    if (view.nextResponder == self) {
        view.nextResponder = self.nextResponder;
        view.allowedTouchTypes = _previousTypes;
        view.wantsRestingTouches = _previousResting;
    }
    self.nextResponder = nil;
    _view = nil;
    _finger = nil;
    _receive = nil;
}

- (void)dealloc {
    [self detach];
}

// Physical points keep a diagonal at 45 degrees on a wide trackpad.
static NSPoint position(NSTouch *touch) {
    NSPoint p = touch.normalizedPosition;
    NSSize size = touch.deviceSize;
    return NSMakePoint(p.x * size.width, (1 - p.y) * size.height);
}

- (void)touchesBeganWithEvent:(NSEvent *)event {
    if (_finger || !_view.window.isKeyWindow) {
        return;
    }
    for (NSTouch *touch in [event touchesMatchingPhase:NSTouchPhaseBegan inView:_view]) {
        if (touch.type == NSTouchTypeIndirect && !touch.isResting) {
            _finger = touch.identity;
            _receive("begin", position(touch));
            return;
        }
    }
}

- (void)touchesMovedWithEvent:(NSEvent *)event {
    for (NSTouch *touch in [event touchesMatchingPhase:NSTouchPhaseMoved inView:_view]) {
        if ([_finger isEqual:touch.identity]) {
            _receive("move", position(touch));
            return;
        }
    }
}

- (void)touchesEndedWithEvent:(NSEvent *)event {
    for (NSTouch *touch in [event touchesMatchingPhase:NSTouchPhaseEnded inView:_view]) {
        if ([_finger isEqual:touch.identity]) {
            _finger = nil;
            _receive(_view.window.isKeyWindow ? "end" : "cancel", position(touch));
            return;
        }
    }
}

- (void)touchesCancelledWithEvent:(NSEvent *)event {
    if (_finger) {
        _finger = nil;
        _receive("cancel", NSZeroPoint);
    }
}
@end
