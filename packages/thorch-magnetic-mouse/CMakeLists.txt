cmake_minimum_required(VERSION 3.20)

project(thorch-magnetic-mouse VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(ECM 6.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)

# Qt6::Widgets is required by KWin::kwin's CMake interface at configure time.
find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets DBus Network)
find_package(KF6 REQUIRED COMPONENTS Config CoreAddons)
find_package(KWin REQUIRED)

find_package(PkgConfig REQUIRED)
pkg_check_modules(ATSPI REQUIRED IMPORTED_TARGET atspi-2 gio-2.0 glib-2.0)

# 1. KWin binary plugin: /usr/lib/qt6/plugins/kwin/plugins/thorch_magnetic_mouse.so
add_library(thorch_magnetic_mouse MODULE
    plugin/main.cpp
    plugin/magneticmouseplugin.cpp
    plugin/haptics.cpp
)
set_target_properties(thorch_magnetic_mouse PROPERTIES PREFIX "")
target_link_libraries(thorch_magnetic_mouse PRIVATE
    KWin::kwin
    Qt6::Core
    Qt6::Gui
    Qt6::DBus
    Qt6::Network
    KF6::ConfigCore
    KF6::CoreAddons
)
install(TARGETS thorch_magnetic_mouse
    DESTINATION "${KDE_INSTALL_PLUGINDIR}/kwin/plugins"
)

# 2. Out-of-process AT-SPI2 spatial indexer: /usr/lib/thorch-a11y-indexer
add_executable(thorch-a11y-indexer
    indexer/main.cpp
)
target_link_libraries(thorch-a11y-indexer PRIVATE
    PkgConfig::ATSPI
)
install(TARGETS thorch-a11y-indexer
    RUNTIME DESTINATION "${KDE_INSTALL_LIBEXECDIR}"
)

# 3. Live control/tuning CLI: /usr/bin/thorch-magneticctl
install(PROGRAMS cli/thorch-magneticctl
    DESTINATION "${CMAKE_INSTALL_BINDIR}"
)
