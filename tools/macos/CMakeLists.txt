cmake_minimum_required(VERSION 3.24)
project(SkateTrackpad LANGUAGES CXX OBJC OBJCXX)

include(FetchContent)
set(GODOTCPP_TARGET template_release CACHE STRING "")
set(GODOTCPP_BUILD_PROFILE "${CMAKE_CURRENT_SOURCE_DIR}/profile.json" CACHE FILEPATH "")
FetchContent_Declare(godot_cpp
    URL https://codeload.github.com/godotengine/godot-cpp/tar.gz/refs/tags/godot-4.5-stable
    URL_HASH SHA256=ac78539c0042554c494ea419549d2de88758d448721aeb0e5d41129aa87e339c)
FetchContent_MakeAvailable(godot_cpp)

add_library(SkateTrackpad SHARED trackpad.mm TrackpadResponder.m)
target_compile_options(SkateTrackpad PRIVATE -fobjc-arc)
target_link_libraries(SkateTrackpad PRIVATE godot::cpp "-framework AppKit")
set_target_properties(SkateTrackpad PROPERTIES OBJCXX_STANDARD 17)
configure_file(trackpad.gdextension.in trackpad.gdextension COPYONLY)
configure_file("${godot_cpp_SOURCE_DIR}/LICENSE.md" godot-cpp-license.txt COPYONLY)

add_executable(trackpad_test test_trackpad.m TrackpadResponder.m)
target_compile_options(trackpad_test PRIVATE -fobjc-arc -Wall -Wextra -Werror)
target_link_libraries(trackpad_test PRIVATE "-framework AppKit")
