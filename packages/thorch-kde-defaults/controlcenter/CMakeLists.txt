# SPDX-FileCopyrightText: 2026 Thorch contributors
# SPDX-License-Identifier: GPL-2.0-or-later

set(BUILD_SHARED_LIBS ON)

add_library(thorch_controlcenter_module SHARED
    controlbackend.h
    controlbackend.cpp
    hapticengine.h
    hapticengine.cpp
    virtualinput.h
    virtualinput.cpp
)

set_target_properties(thorch_controlcenter_module PROPERTIES
    CXX_VISIBILITY_PRESET default
    VISIBILITY_INLINES_HIDDEN OFF
)

ecm_add_qml_module(thorch_controlcenter_module
    URI org.thorch.controlcenter
    VERSION 1.0
    GENERATE_PLUGIN_SOURCE
)

target_link_libraries(thorch_controlcenter_module PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::DBus
)

ecm_target_qml_sources(thorch_controlcenter_module SOURCES
    qml/GlyphIcon.qml
    qml/LaptopInputView.qml
    qml/VitalsView.qml
    qml/SystemSettingsView.qml
    qml/ControlDashboard.qml
)

install(TARGETS thorch_controlcenter_module ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})
ecm_finalize_qml_module(thorch_controlcenter_module DESTINATION ${KDE_INSTALL_QMLDIR})

qt_add_executable(thorch-bottom-shell
    main.cpp
)

set_source_files_properties(qml/StatusBarWindow.qml PROPERTIES QT_RESOURCE_ALIAS StatusBarWindow.qml)
set_source_files_properties(qml/HomeDashboardWindow.qml PROPERTIES QT_RESOURCE_ALIAS HomeDashboardWindow.qml)
set_source_files_properties(qml/OverlayDrawerWindow.qml PROPERTIES QT_RESOURCE_ALIAS OverlayDrawerWindow.qml)

qt_add_qml_module(thorch-bottom-shell
    URI org.thorch.bottomshell
    VERSION 1.0
    QML_FILES
        qml/StatusBarWindow.qml
        qml/HomeDashboardWindow.qml
        qml/OverlayDrawerWindow.qml
)

target_link_libraries(thorch-bottom-shell PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::DBus
    LayerShellQt::Interface
    thorch_controlcenter_module
)

install(TARGETS thorch-bottom-shell DESTINATION ${KDE_INSTALL_LIBDIR})
