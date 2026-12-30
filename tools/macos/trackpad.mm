#import "TrackpadResponder.h"

#include <godot_cpp/classes/display_server.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

// One instance lives with the gameplay scene. AppKit only delivers input.
// The same physics tick that samples WASD consumes each gesture.
class SkateTrackpad : public RefCounted {
    GDCLASS(SkateTrackpad, RefCounted)
    SkateTrackpadResponder *responder = nil;

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("start", "receive"), &SkateTrackpad::start);
        ClassDB::bind_method(D_METHOD("stop"), &SkateTrackpad::stop);
    }

public:
    bool start(const Callable &receive) {
        stop();
        auto handle = DisplayServer::get_singleton()->window_get_native_handle(DisplayServer::WINDOW_VIEW);
        NSView *view = (__bridge NSView *)(void *)handle;
        if (!view || !receive.is_valid()) {
            return false;
        }
        Callable listener = receive;
        responder = [[SkateTrackpadResponder alloc] initWithView:view receive:^(const char *phase, NSPoint p) {
            if (listener.is_valid()) {
                listener.call(StringName(phase), Vector2(p.x, p.y));
            }
        }];
        return responder != nil;
    }

    void stop() {
        [responder detach];
        responder = nil;
    }

    ~SkateTrackpad() override { stop(); }
};

extern "C" GDExtensionBool GDE_EXPORT skate_trackpad_init(GDExtensionInterfaceGetProcAddress get_proc,
        GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
    GDExtensionBinding::InitObject binding(get_proc, library, init);
    binding.register_initializer([](ModuleInitializationLevel level) {
        if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
            GDREGISTER_CLASS(SkateTrackpad);
        }
    });
    binding.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return binding.init();
}
