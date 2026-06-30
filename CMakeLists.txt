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
# Prefer system headers; fall back to pre-extracted vendor dir (populated by
# tools/ensure_boost.sh called from dub's preBuildCommands).
if (DEFINED BOOST_INCLUDE_DIR AND EXISTS "${BOOST_INCLUDE_DIR}/boost/graph/adjacency_list.hpp")
    # Caller explicitly set BOOST_INCLUDE_DIR (from ensure_boost.sh output)
    message(STATUS "Boost: using provided path ${BOOST_INCLUDE_DIR}")
elseif (EXISTS "/usr/include/boost/graph/adjacency_list.hpp")
    set(BOOST_INCLUDE_DIR "/usr/include")
    message(STATUS "Boost: found at /usr/include")
elseif (EXISTS "${CMAKE_CURRENT_BINARY_DIR}/vendor/usr/include/boost/graph/adjacency_list.hpp")
    set(BOOST_INCLUDE_DIR "${CMAKE_CURRENT_BINARY_DIR}/vendor/usr/include")
    message(STATUS "Boost: found in vendor dir")
else()
    message(FATAL_ERROR
        "Boost development headers not found.\n"
        "On Fedora: sudo dnf install boost-devel\n"
        "On Ubuntu: sudo apt install libboost-dev libboost-graph-dev\n"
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
add_subdirectory(${LEMON_SRC} ${LEMON_BIN} EXCLUDE_FROM_ALL)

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
#   Optimizer.cu   — CUDA path; we compile the CPU optimizer.cpp instead

set(QF_SRC_DIR "${CMAKE_CURRENT_SOURCE_DIR}/extern/QuadriFlow/src")

file(GLOB QF_SOURCES "${QF_SRC_DIR}/*.cpp")
list(REMOVE_ITEM QF_SOURCES "${QF_SRC_DIR}/main.cpp")
list(REMOVE_ITEM QF_SOURCES "${QF_SRC_DIR}/post-solver.cpp")
# Optimizer.cu is a CUDA source; there is also optimizer.cpp which is the
# CPU version. Both define the same symbols behind #ifdef WITH_CUDA guards,
# so removing the .cu is safe for CPU-only builds.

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

# Suppress upstream warnings that are noisy but harmless.
target_compile_options(quadriflow_shim PRIVATE
    -O2
    -Wno-deprecated-declarations
    -Wno-sign-compare
    -Wno-int-in-bool-context
    -Wno-unused-function
    -Wno-unused-variable
)

# install rule so dub can find the archive
install(TARGETS quadriflow_shim ARCHIVE DESTINATION lib)
install(FILES include/quadriflow_c.h DESTINATION include)
