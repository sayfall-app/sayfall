# whisper.cpp for the app and llama.cpp for PolishWorker, both on the ggml that comes with llama.cpp.
# transcribe.cpp carries its own patched ggml, so QwenWorker is a separate build (../CMakeLists.txt).
cmake_minimum_required(VERSION 3.20)
project(SayfallEngines LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 17)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
# Any Apple silicon Mac, not only the one that builds. Metal code is embedded for devices
# that cannot use the precompiled library (metallib.patch).
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_METAL_EMBED_LIBRARY ON CACHE BOOL "" FORCE)
add_compile_definitions(SAYFALL_METALLIB=Engines)
foreach(part COMMON TESTS TOOLS EXAMPLES SERVER APP UI)
    set(LLAMA_BUILD_${part} OFF CACHE BOOL "" FORCE)
endforeach()
set(LLAMA_OPENSSL OFF CACHE BOOL "" FORCE)
foreach(part TESTS EXAMPLES SERVER)
    set(WHISPER_BUILD_${part} OFF CACHE BOOL "" FORCE)
endforeach()
add_subdirectory(../.build/llama-src llama EXCLUDE_FROM_ALL)
add_subdirectory(../.build/whisper-src whisper EXCLUDE_FROM_ALL)
add_executable(PolishWorker ../Sources/PolishWorker.cpp)
target_link_libraries(PolishWorker PRIVATE llama)
