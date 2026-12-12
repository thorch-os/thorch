cmake_minimum_required(VERSION 3.20)
project(thorch-tools VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Core DBus Gui Quick Qml QuickControls2)
qt_standard_project_setup(REQUIRES 6.5)
qt_policy(SET QTP0004 NEW)

qt_add_executable(thorch-tools
    app/main.cpp
    app/toolsbackend.h
    app/toolsbackend.cpp
)

qt_add_qml_module(thorch-tools
    URI org.thorch.tools
    VERSION 1.0
    QML_FILES
        qml/Main.qml
)

target_include_directories(thorch-tools PRIVATE app)

target_link_libraries(thorch-tools PRIVATE
    Qt6::Core
    Qt6::DBus
    Qt6::Gui
    Qt6::Quick
    Qt6::Qml
    Qt6::QuickControls2
)

include(GNUInstallDirs)
install(TARGETS thorch-tools RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
