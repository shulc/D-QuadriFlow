cmake_minimum_required(VERSION 3.14)
project(d_quadriflow CXX)

set(CMAKE_CXX_STANDARD 14)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)

# ---- Eigen (header-only, bundled submodule at extern/eigen) ----------------
# QuadriFlow uses Eigen::MatrixXd, VectorXd, Vector3d, Vector4i etc.
set(EIGEN_INCLUDE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/extern/eigen")
if (NOT EXISTS "${EIGEN_INCLUDE_DIR}/Eigen/Core")
    message(FATAL_ERROR "Eigen submodule not populated. Run: git submodule update --init --recursive")
endif()

# ---- Boost (header-only graph algorithms) ----------------------------------
# QuadriFlow's flow.hpp uses boost::adjacency_list,
# boykov_kolmogorov_max_flow, edmonds_karp_max_flow, push_relabel_max_flow.
# All are header-only — no compiled Boost library is required.
#
# Search order: explicit -DBOOST_INCLUDE_DIR, common system/brew/vcpkg paths,
# vendored fallback (populated by tools/ensure_boost.sh).
if (DEFINED BOOST_INCLUDE_DIR AND EXISTS "${BOOST_INCLUDE_DIR}/boost/graph/adjacency_list.hpp")
    # Caller explicitly set BOOST_INCLUDE_DIR (from ensure_boost.sh output)
    message(STATUS "Boost: using provided path ${BOOST_INCLUDE_DIR}")
elseif (EXISTS "/usr/include/boost/graph/adjacency_list.hpp")
    set(BOOST_INCLUDE_DIR "/usr/include")
    message(STATUS "Boost: found at /usr/include")
elseif (EXISTS "/opt/homebrew/include/boost/graph/adjacency_list.hpp")
    # Homebrew on Apple Silicon (arm64)
    set(BOOST_INCLUDE_DIR "/opt/homebrew/include")
    message(STATUS "Boost: found at /opt/homebrew/include (Homebrew arm64)")
elseif (EXISTS "/usr/local/include/boost/graph/adjacency_list.hpp")
    # Homebrew on Intel macOS
    set(BOOST_INCLUDE_DIR "/usr/local/include")
    message(STATUS "Boost: found at /usr/local/include (Homebrew x86_64)")
elseif (WIN32 AND DEFINED ENV{VCPKG_INSTALLATION_ROOT} AND
        EXISTS "$ENV{VCPKG_INSTALLATION_ROOT}/installed/x64-windows/include/boost/graph/adjacency_list.hpp")
    # vcpkg on Windows CI runners
    set(BOOST_INCLUDE_DIR "$ENV{VCPKG_INSTALLATION_ROOT}/installed/x64-windows/include")
    message(STATUS "Boost: found via vcpkg at ${BOOST_INCLUDE_DIR}")
elseif (EXISTS "${CMAKE_CURRENT_BINARY_DIR}/vendor/usr/include/boost/graph/adjacency_list.hpp")
    set(BOOST_INCLUDE_DIR "${CMAKE_CURRENT_BINARY_DIR}/vendor/usr/include")
    message(STATUS "Boost: found in vendor dir")
else()
    message(FATAL_ERROR
        "Boost development headers not found.\n"
        "On Fedora: sudo dnf install boost-devel\n"
        "On Ubuntu: sudo apt install libboost-dev libboost-graph-dev\n"
        "On macOS:  brew install boost\n"
        "On Windows: vcpkg install boost-graph:x64-windows\n"
        "Or run: tools/ensure_boost.sh from the repo root before cmake.")
endif()

# ---- LEMON (bundled with QuadriFlow at extern/QuadriFlow/3rd/lemon-1.3.1) --
# LEMON provides the NetworkSimplex max-flow algorithm used by the default
# QuadriFlow pipeline. Its CMakeLists.txt generates lemon/config.h in the
# binary dir, so we need two include paths.
set(LEMON_SRC "${CMAKE_CURRENT_SOURCE_DIR}/extern/QuadriFlow/3rd/lemon-1.3.1")
set(LEMON_BIN "${CMAKE_CURRENT_BINARY_DIR}/lemon_build")
if (NOT EXISTS "${LEMON_SRC}/CMakeLists.txt")
    message(FATAL_ERROR "QuadriFlow submodule not populated. Run: git submodule update --init --recursive")
endif()

# Shadow install() so LEMON's CMakeLists does not emit any install rules
# (we never install LEMON itself; only our shim lib is installed).
function(install)
endfunction()

# LEMON 1.3.1 declares cmake_minimum_required(VERSION 3.1), which CMake ≥ 3.29
# refuses outright. Setting this cache variable before add_subdirectory() tells
# CMake to treat any VERSION < 3.5 as 3.5 so configure still succeeds.
set(CMAKE_POLICY_VERSION_MINIMUM 3.5 CACHE STRING "" FORCE)

add_subdirectory(${LEMON_SRC} ${LEMON_BIN} EXCLUDE_FROM_ALL)

# LEMON is old code; suppress MSVC noise and add needed defines.
if(MSVC)
    target_compile_definitions(lemon PRIVATE NOMINMAX _USE_MATH_DEFINES)
    target_compile_options(lemon PRIVATE /W0 /bigobj)
endif()

set(LEMON_INCLUDE_DIRS
    "${LEMON_SRC}"
    "${LEMON_BIN}"            # generated lemon/config.h is at ${LEMON_BIN}/lemon/config.h
                              # so we need ${LEMON_BIN} on the include path for
                              # #include <lemon/config.h> to resolve correctly
)

# ---- QuadriFlow source files -----------------------------------------------
# We compile QuadriFlow's src/*.cpp directly rather than using
# add_subdirectory(extern/QuadriFlow) so we can supply our own Eigen/Boost
# include paths and avoid QuadriFlow's find_package(Boost REQUIRED) etc.
#
# Excluded from compilation:
#   main.cpp       — CLI entry point; we supply our own (quadriflow_c.cpp)
#   post-solver.cpp— requires Ceres; its only call-site is commented out
#   Optimizer.cu   — CUDA source; globbing *.cpp already skips it

set(QF_SRC_DIR "${CMAKE_CURRENT_SOURCE_DIR}/extern/QuadriFlow/src")

file(GLOB QF_SOURCES "${QF_SRC_DIR}/*.cpp")
list(REMOVE_ITEM QF_SOURCES "${QF_SRC_DIR}/main.cpp")
list(REMOVE_ITEM QF_SOURCES "${QF_SRC_DIR}/post-solver.cpp")

# ---- The shim library -------------------------------------------------------
add_library(quadriflow_shim STATIC
    csrc/quadriflow_c.cpp
    ${QF_SOURCES}
)

target_include_directories(quadriflow_shim
    PUBLIC  ${CMAKE_CURRENT_SOURCE_DIR}/include
    PRIVATE ${QF_SRC_DIR}
    PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/extern/QuadriFlow/3rd/pcg32
    PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/extern/QuadriFlow/3rd/pss
    PRIVATE ${EIGEN_INCLUDE_DIR}
    PRIVATE ${BOOST_INCLUDE_DIR}
    PRIVATE ${LEMON_INCLUDE_DIRS}
)

target_link_libraries(quadriflow_shim PRIVATE lemon)

if(MSVC)
    # /bigobj: QuadriFlow TUs with heavy Eigen/Boost templates exceed default section limit.
    # NOMINMAX + _USE_MATH_DEFINES: Windows.h macros clash with std::min/max and M_PI.
    target_compile_definitions(quadriflow_shim PRIVATE NOMINMAX _USE_MATH_DEFINES)
    target_compile_options(quadriflow_shim PRIVATE /bigobj /W0)
else()
    # Suppress upstream warnings that are noisy but harmless.
    target_compile_options(quadriflow_shim PRIVATE
        -O2
        -Wno-deprecated-declarations
        -Wno-sign-compare
        -Wno-int-in-bool-context
        -Wno-unused-function
        -Wno-unused-variable
    )
endif()

# install rule so dub can find the archive
install(TARGETS quadriflow_shim ARCHIVE DESTINATION lib)
install(FILES include/quadriflow_c.h DESTINATION include)
