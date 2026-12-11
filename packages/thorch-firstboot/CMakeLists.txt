cmake_minimum_required(VERSION 3.20)
project(thorch-firstboot VERSION 2.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Quick Qml QuickControls2)
qt_standard_project_setup(REQUIRES 6.5)
qt_policy(SET QTP0004 NEW)

qt_add_executable(thorch-firstboot
    app/main.cpp
    app/firstbootbackend.h
    app/firstbootbackend.cpp
)

qt_add_qml_module(thorch-firstboot
    URI org.thorch.firstboot
    VERSION 1.0
    QML_FILES
        qml/Main.qml
)

target_include_directories(thorch-firstboot PRIVATE app)

target_link_libraries(thorch-firstboot PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Quick
    Qt6::Qml
    Qt6::QuickControls2
)

include(GNUInstallDirs)
install(TARGETS thorch-firstboot RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
