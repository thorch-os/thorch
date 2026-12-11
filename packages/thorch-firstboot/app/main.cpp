// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "firstbootbackend.h"

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QStringList>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("Thorch Setup"));
    app.setDesktopFileName(QStringLiteral("thorch-firstboot"));
    app.setOrganizationName(QStringLiteral("Thorch"));

    const QStringList args = app.arguments();
    if (args.contains(QStringLiteral("--autostart")) && FirstBootBackend::isCompleted()) {
        return 0;
    }

    if (!qEnvironmentVariableIsSet("THORCH_VIRTUAL_KEYBOARD_CONNECTOR")) {
        qputenv("THORCH_VIRTUAL_KEYBOARD_CONNECTOR", "DSI-1");
    }
    if (!qEnvironmentVariableIsSet("QT_QUICK_CONTROLS_STYLE")) {
        QQuickStyle::setStyle(QStringLiteral("Basic"));
    }

    FirstBootBackend backend;
    QQmlApplicationEngine engine;
    engine.setInitialProperties({{QStringLiteral("backend"), QVariant::fromValue(&backend)}});
    QObject::connect(&backend, &FirstBootBackend::setupFinished, &app, &QGuiApplication::quit);
    QObject::connect(&engine,
                     &QQmlApplicationEngine::objectCreationFailed,
                     &app,
                     []() { QCoreApplication::exit(EXIT_FAILURE); },
                     Qt::QueuedConnection);
    engine.loadFromModule(QStringLiteral("org.thorch.firstboot"), QStringLiteral("Main"));

    return app.exec();
}
