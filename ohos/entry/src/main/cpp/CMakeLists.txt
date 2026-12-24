cmake_minimum_required(VERSION 3.5.0)
project(flclash_vpn)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

add_library(flclash_vpn SHARED vpn_bridge.cpp)
target_compile_features(flclash_vpn PRIVATE cxx_std_17)
target_include_directories(flclash_vpn PUBLIC ${NATIVERENDER_ROOT_PATH})
target_link_libraries(flclash_vpn PUBLIC libace_napi.z.so libhilog_ndk.z.so)
