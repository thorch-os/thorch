// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "toolsbackend.h"

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickStyle>
#include <QStringList>

namespace
{
int initialPageIndex(const QStringList &args)
{
    for (int i = 1; i < args.size(); ++i) {
        QString page;
        if (args[i] == QLatin1String("--page") && i + 1 < args.size()) {
            page = args[i + 1];
        } else if (args[i].startsWith(QLatin1String("--page="))) {
            page = args[i].mid(7);
        } else {
            continue;
        }
        const QString normalized = page.trimmed().toLower();
        if (normalized == QLatin1String("overview")) {
            return 0;
        }
        if (normalized == QLatin1String("storage") || normalized == QLatin1String("install")) {
            return 1;
        }
        if (normalized == QLatin1String("bootloader") || normalized == QLatin1String("openabl")) {
            return 2;
        }
        if (normalized == QLatin1String("controller") || normalized == QLatin1String("gamepad")) {
            return 3;
        }
        if (normalized == QLatin1String("software") || normalized == QLatin1String("apps") || normalized == QLatin1String("gaming")) {
            return 4;
        }
        if (normalized == QLatin1String("updates") || normalized == QLatin1String("ota") || normalized == QLatin1String("rollback")) {
            return 5;
        }
    }
    return 0;
}

QString bootstrapTargetFromArgs(const QStringList &args)
{
    if (args.contains(QStringLiteral("--bootstrap-steam"))) {
        return QStringLiteral("steam");
    }
    if (args.contains(QStringLiteral("--bootstrap-proton"))) {
        return QStringLiteral("proton");
    }
    if (args.contains(QStringLiteral("--bootstrap-heroic"))) {
        return QStringLiteral("heroic");
    }
    return {};
}
} // namespace

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("Thorch Tools"));
    app.setDesktopFileName(QStringLiteral("thorch-tools"));
    app.setOrganizationName(QStringLiteral("Thorch"));

    if (!qEnvironmentVariableIsSet("THORCH_VIRTUAL_KEYBOARD_CONNECTOR")) {
        qputenv("THORCH_VIRTUAL_KEYBOARD_CONNECTOR", "DSI-1");
    }
    if (!qEnvironmentVariableIsSet("QT_QUICK_CONTROLS_STYLE")) {
        QQuickStyle::setStyle(QStringLiteral("Basic"));
    }

    const QStringList args = app.arguments();
    const QString bootstrapTarget = bootstrapTargetFromArgs(args);

    ToolsBackend backend(!bootstrapTarget.isEmpty());
    QQmlApplicationEngine engine;
    engine.setInitialProperties({
        {QStringLiteral("backend"), QVariant::fromValue(&backend)},
        {QStringLiteral("initialTab"), initialPageIndex(args)},
        {QStringLiteral("bootstrapTarget"), bootstrapTarget},
    });
    QObject::connect(&backend, &ToolsBackend::bootstrapExitRequested, &app, [](int code) {
        QCoreApplication::exit(code);
    });
    QObject::connect(&engine,
                     &QQmlApplicationEngine::objectCreationFailed,
                     &app,
                     []() { QCoreApplication::exit(EXIT_FAILURE); },
                     Qt::QueuedConnection);
    engine.loadFromModule(QStringLiteral("org.thorch.tools"), QStringLiteral("Main"));

    const int rc = app.exec();
    if (!bootstrapTarget.isEmpty() && !backend.bootstrapSucceeded()) {
        return rc == 0 ? 1 : rc;
    }
    return rc;
}
