#import "TrackpadResponder.h"

// Exercise the real NSView responder chain without a window or a physical pad.
// AppKit has no public constructor for a trackpad event or its touch snapshots.
@interface TestView : NSView
@property BOOL key;
@end
@implementation TestView
- (NSWindow *)window { return _key ? (NSWindow *)self : nil; }
- (BOOL)isKeyWindow { return _key; }
@end

@interface Contact : NSObject
@property NSTouchPhase phase;
@property NSTouchType type;
@property (strong) NSNumber *identity;
@property NSPoint normalizedPosition;
@property (getter=isResting) BOOL resting;
@end
@implementation Contact
- (NSSize)deviceSize { return NSMakeSize(400, 250); }
- (NSSet *)touchesMatchingPhase:(NSTouchPhase)phase inView:(NSView *)view {
    return (view && phase == _phase) ? [NSSet setWithObject:self] : [NSSet set];
}
@end

static void sendContact(TestView *view, NSTouchPhase phase, int finger, NSPoint position, BOOL resting) {
    Contact *contact = [Contact new];
    contact.phase = phase;
    contact.type = NSTouchTypeIndirect;
    contact.identity = @(finger);
    contact.normalizedPosition = position;
    contact.resting = resting;
    NSEvent *event = (NSEvent *)contact;
    switch (phase) {
        case NSTouchPhaseBegan: [view touchesBeganWithEvent:event]; break;
        case NSTouchPhaseMoved: [view touchesMovedWithEvent:event]; break;
        case NSTouchPhaseEnded: [view touchesEndedWithEvent:event]; break;
        case NSTouchPhaseCancelled: [view touchesCancelledWithEvent:event]; break;
        default: abort();
    }
}

#define CHECK(test) do { if (!(test)) { fprintf(stderr, "Failed: %s\n", #test); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        TestView *view = [TestView new];
        NSResponder *parent = [NSResponder new];
        view.nextResponder = parent;
        view.allowedTouchTypes = NSTouchTypeMaskDirect;
        NSMutableArray *events = [NSMutableArray array];
        SkateTrackpadResponder *pad = [[SkateTrackpadResponder alloc] initWithView:view
            receive:^(const char *phase, NSPoint point) {
                [events addObject:[NSString stringWithFormat:@"%s %.0f %.0f", phase, point.x, point.y]];
            }];
        CHECK(view.wantsRestingTouches && (view.allowedTouchTypes & NSTouchTypeMaskIndirect));
        CHECK(view.nextResponder == pad && pad.nextResponder == parent);
        sendContact(view, NSTouchPhaseBegan, 1, NSZeroPoint, NO);
        view.key = YES;
        sendContact(view, NSTouchPhaseBegan, 2, NSZeroPoint, YES);
        sendContact(view, NSTouchPhaseBegan, 3, NSMakePoint(.25, .4), NO);
        sendContact(view, NSTouchPhaseBegan, 4, NSZeroPoint, NO);
        sendContact(view, NSTouchPhaseMoved, 4, NSZeroPoint, NO);
        sendContact(view, NSTouchPhaseEnded, 4, NSZeroPoint, NO);
        sendContact(view, NSTouchPhaseMoved, 3, NSMakePoint(.375, .6), YES);
        sendContact(view, NSTouchPhaseEnded, 3, NSMakePoint(.50, .8), NO);
        sendContact(view, NSTouchPhaseBegan, 5, NSZeroPoint, NO);
        sendContact(view, NSTouchPhaseCancelled, 5, NSZeroPoint, NO);
        sendContact(view, NSTouchPhaseEnded, 5, NSZeroPoint, NO);
        sendContact(view, NSTouchPhaseBegan, 6, NSZeroPoint, NO);
        view.key = NO;
        sendContact(view, NSTouchPhaseEnded, 6, NSZeroPoint, NO);
        NSArray *expected = @[@"begin 100 150", @"move 150 100", @"end 200 50",
                              @"begin 0 250", @"cancel 0 0", @"begin 0 250", @"cancel 0 250"];
        CHECK([events isEqualToArray:expected]);
        [pad detach];
        CHECK(view.nextResponder == parent && !view.wantsRestingTouches);
        CHECK(view.allowedTouchTypes == NSTouchTypeMaskDirect);
        puts("PASS: AppKit touch routing, identity, coordinates, cancellation and teardown");
        return 0;
    }
}
