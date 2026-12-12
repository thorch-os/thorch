// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "controlbackend.h"

#include <LayerShellQt/Shell>
#include <LayerShellQt/Window>

#include <QDBusConnection>
#include <QDir>
#include <QGuiApplication>
#include <QLockFile>
#include <QProcess>
#include <QProcessEnvironment>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQuickWindow>
#include <QScreen>
#include <QStandardPaths>
#include <QTimer>

#include <cstdio>
#include <memory>

namespace
{
constexpr int kStatusBarHeight = 28;

QScreen *findBottomScreen(const QString &targetConnector)
{
    const QList<QScreen *> screens = QGuiApplication::screens();
    for (QScreen *screen : screens) {
        if (screen && screen->name() == targetConnector) {
            return screen;
        }
    }
    return nullptr;
}

void configureStatusBarLayer(QQuickWindow *win, QScreen *screen)
{
    if (!win || !screen) {
        return;
    }
    win->setScreen(screen);
    const QRect geom = screen->geometry();
    win->setGeometry(geom.x(), geom.y(), geom.width(), kStatusBarHeight);
    if (auto *ls = LayerShellQt::Window::get(win)) {
        ls->setScreen(screen);
        ls->setAnchors(LayerShellQt::Window::Anchors(
            LayerShellQt::Window::AnchorTop
            | LayerShellQt::Window::AnchorLeft
            | LayerShellQt::Window::AnchorRight));
        ls->setExclusiveEdge(LayerShellQt::Window::AnchorTop);
        ls->setExclusiveZone(kStatusBarHeight);
        ls->setDesiredSize(QSize(0, kStatusBarHeight));
        ls->setLayer(LayerShellQt::Window::LayerTop);
        ls->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        ls->setActivateOnShow(false);
        ls->setCloseOnDismissed(false);
        ls->setScope(QStringLiteral("thorch-status-bar"));
    }
}

void configureHomeDashboardLayer(QQuickWindow *win, QScreen *screen)
{
    if (!win || !screen) {
        return;
    }
    win->setScreen(screen);
    const QRect geom = screen->geometry();
    win->setGeometry(geom.x(), geom.y() + kStatusBarHeight, geom.width(), qMax(100, geom.height() - kStatusBarHeight));
    if (auto *ls = LayerShellQt::Window::get(win)) {
        ls->setScreen(screen);
        ls->setAnchors(LayerShellQt::Window::Anchors(
            LayerShellQt::Window::AnchorTop
            | LayerShellQt::Window::AnchorBottom
            | LayerShellQt::Window::AnchorLeft
            | LayerShellQt::Window::AnchorRight));
        ls->setExclusiveZone(0);
        ls->setLayer(LayerShellQt::Window::LayerBottom);
        ls->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        ls->setActivateOnShow(false);
        ls->setCloseOnDismissed(false);
        ls->setScope(QStringLiteral("thorch-home-dashboard"));
    }
}

void configureOverlayLayer(QQuickWindow *win, QScreen *screen)
{
    if (!win || !screen) {
        return;
    }
    win->setScreen(screen);
    win->setGeometry(screen->geometry());
    if (auto *ls = LayerShellQt::Window::get(win)) {
        ls->setScreen(screen);
        ls->setAnchors(LayerShellQt::Window::Anchors(
            LayerShellQt::Window::AnchorTop
            | LayerShellQt::Window::AnchorBottom
            | LayerShellQt::Window::AnchorLeft
            | LayerShellQt::Window::AnchorRight));
        ls->setExclusiveZone(-1);
        ls->setLayer(LayerShellQt::Window::LayerOverlay);
        ls->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        ls->setActivateOnShow(false);
        ls->setCloseOnDismissed(false);
        ls->setScope(QStringLiteral("thorch-control-center"));
    }
}
} // namespace

class ShellController : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.thorch.BottomShell")
    Q_PROPERTY(ControlBackend *backend READ backend CONSTANT)
    Q_PROPERTY(bool overlayOpen READ overlayOpen NOTIFY overlayOpenChanged)
    Q_PROPERTY(int currentTab READ currentTab WRITE setCurrentTab NOTIFY currentTabChanged)

public:
    explicit ShellController(const QString &targetConnector, QObject *parent = nullptr)
        : QObject(parent)
        , m_targetConnector(targetConnector)
    {
        m_backend.setActive(false);
    }

    ControlBackend *backend() { return &m_backend; }
    bool overlayOpen() const { return m_overlayOpen; }
    int currentTab() const { return m_currentTab; }

    void setCurrentTab(int tab)
    {
        const int bounded = qBound(0, tab, 6);
        if (m_currentTab == bounded) {
            return;
        }
        const int previous = m_currentTab;
        m_currentTab = bounded;
        const bool wasInput = (previous == 1 || previous == 2);
        const bool isInput = (m_currentTab == 1 || m_currentTab == 2);
        if (wasInput && !isInput) {
            m_backend.laptopReleaseAll();
        }
        m_backend.setVitalsActive(m_currentTab == 5);
        m_backend.setControlsActive(m_currentTab == 0 || m_currentTab == 6);
        if (isInput) {
            m_backend.laptopEnsureReady();
            m_backend.dismissSystemKeyboard();
        } else if (m_currentTab == 3) {
            if (m_backend.installedApps().isEmpty()) {
                m_backend.refreshApps();
            }
        } else if (m_currentTab == 4) {
            m_backend.refreshWindows();
        }
        Q_EMIT currentTabChanged();
    }

    void attachWindows(QQuickWindow *barWindow, QQuickWindow *homeWindow, QQuickWindow *overlayWindow)
    {
        m_barWindow = barWindow;
        m_homeWindow = homeWindow;
        m_overlayWindow = overlayWindow;
        const auto syncExpose = [this]() {
            const bool exposed = (m_barWindow && m_barWindow->isExposed())
                || (m_homeWindow && m_homeWindow->isExposed())
                || (m_overlayWindow && m_overlayWindow->isExposed());
            if (findBottomScreen(m_targetConnector) != nullptr) {
                m_backend.setIdleIntervalMs(exposed ? 5000 : 0);
            }
        };
        if (m_barWindow) {
            connect(m_barWindow, &QWindow::visibleChanged, this, syncExpose);
        }
        if (m_homeWindow) {
            connect(m_homeWindow, &QWindow::visibleChanged, this, syncExpose);
        }
        if (m_overlayWindow) {
            connect(m_overlayWindow, &QWindow::visibleChanged, this, syncExpose);
        }
        syncScreens();
    }

    void syncScreens()
    {
        QScreen *screen = findBottomScreen(m_targetConnector);
        if (!screen) {
            m_backend.laptopReleaseAll();
            m_backend.setIdleIntervalMs(0);
            if (m_overlayWindow && m_overlayWindow->isVisible()) {
                m_overlayWindow->hide();
            }
            if (m_overlayOpen) {
                m_overlayOpen = false;
                Q_EMIT overlayOpenChanged();
            }
            if (m_homeWindow && m_homeWindow->isVisible()) {
                m_homeWindow->hide();
            }
            if (m_barWindow && m_barWindow->isVisible()) {
                m_barWindow->hide();
            }
            return;
        }

        if (m_barWindow) {
            const bool screenChanged = m_barWindow->isVisible() && m_barWindow->screen() != screen;
            if (screenChanged) {
                m_barWindow->hide();
            }
            const bool needShow = !m_barWindow->isVisible();
            configureStatusBarLayer(m_barWindow, screen);
            if (needShow) {
                m_barWindow->show();
            }
        }
        if (m_homeWindow) {
            const bool screenChanged = m_homeWindow->isVisible() && m_homeWindow->screen() != screen;
            if (screenChanged) {
                m_homeWindow->hide();
            }
            const bool needShow = !m_homeWindow->isVisible();
            configureHomeDashboardLayer(m_homeWindow, screen);
            if (needShow) {
                m_homeWindow->show();
            }
        }
        if (m_overlayWindow) {
            configureOverlayLayer(m_overlayWindow, screen);
        }
        m_backend.setIdleIntervalMs(5000);
        m_backend.setVitalsActive(m_currentTab == 5);
        m_backend.setControlsActive(m_currentTab == 0 || m_currentTab == 6);
    }

    Q_INVOKABLE void openOverlay()
    {
        QScreen *screen = findBottomScreen(m_targetConnector);
        if (!screen || !m_overlayWindow) {
            return;
        }
        if (!m_overlayWindow->isVisible()) {
            configureOverlayLayer(m_overlayWindow, screen);
            m_overlayWindow->show();
        }
        m_overlayWindow->raise();
        m_backend.setActive(true);
        if (m_currentTab == 1 || m_currentTab == 2) {
            m_backend.laptopEnsureReady();
            m_backend.dismissSystemKeyboard();
        } else if (m_currentTab == 3 && m_backend.installedApps().isEmpty()) {
            m_backend.refreshApps();
        } else if (m_currentTab == 4) {
            m_backend.refreshWindows();
        }
        if (!m_overlayOpen) {
            m_overlayOpen = true;
            Q_EMIT overlayOpenChanged();
        }
    }

    Q_INVOKABLE void closeOverlay()
    {
        m_backend.laptopReleaseAll();
        m_backend.setActive(false);
        if (!m_overlayOpen) {
            if (m_overlayWindow && m_overlayWindow->isVisible()) {
                m_overlayWindow->hide();
            }
            return;
        }
        m_overlayOpen = false;
        Q_EMIT overlayOpenChanged();
        QTimer::singleShot(260, this, &ShellController::notifyOverlayHidden);
    }

    Q_INVOKABLE void toggleOverlay()
    {
        if (m_overlayOpen) {
            closeOverlay();
        } else {
            openOverlay();
        }
    }

    Q_INVOKABLE void notifyOverlayHidden()
    {
        if (!m_overlayOpen && m_overlayWindow && m_overlayWindow->isVisible()) {
            m_overlayWindow->hide();
        }
    }

public Q_SLOTS:
    void open() { openOverlay(); }
    void close() { closeOverlay(); }
    void toggle() { toggleOverlay(); }
    void setTab(int tab) { setCurrentTab(tab); }
    void updateWindowList(const QString &json) { m_backend.setWindowListJson(json); }
    void reloadTheme() { m_backend.reloadTheme(); }

Q_SIGNALS:
    void overlayOpenChanged();
    void currentTabChanged();

private:
    QString m_targetConnector;
    ControlBackend m_backend;
    QQuickWindow *m_barWindow = nullptr;
    QQuickWindow *m_homeWindow = nullptr;
    QQuickWindow *m_overlayWindow = nullptr;
    bool m_overlayOpen = false;
    int m_currentTab = 0;
};

int main(int argc, char *argv[])
{
    LayerShellQt::Shell::useLayerShell();

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("thorch-bottom-shell"));
    app.setDesktopFileName(QStringLiteral("org.thorch.BottomShell"));
    app.setQuitOnLastWindowClosed(false);

    const QString sessionVariant = qEnvironmentVariable("KDE_SESSION_VARIANT");
    const QString desktopSession = qEnvironmentVariable("DESKTOP_SESSION");
    if (sessionVariant == QLatin1String("mobile") || desktopSession.contains(QLatin1String("plasma-mobile"))) {
        return 0;
    }

    QString runtimeDir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (runtimeDir.isEmpty()) {
        runtimeDir = QDir::tempPath();
    }
    QLockFile lockFile(runtimeDir + QStringLiteral("/thorch-bottom-shell.lock"));
    lockFile.setStaleLockTime(0);
    if (!lockFile.tryLock(100)) {
        return 0;
    }

    const QString targetConnector = qEnvironmentVariable("THORCH_BOTTOM_SHELL_CONNECTOR", QStringLiteral("DSI-1"));
    ShellController controller(targetConnector);

    auto bus = QDBusConnection::sessionBus();
    bus.registerService(QStringLiteral("org.thorch.BottomShell"));
    bus.registerObject(QStringLiteral("/BottomShell"), &controller, QDBusConnection::ExportAllSlots);

    QQmlApplicationEngine engine;
    const QString buildQmlDir = QCoreApplication::applicationDirPath();
    if (QDir(buildQmlDir + QStringLiteral("/org/thorch/controlcenter")).exists()) {
        engine.addImportPath(buildQmlDir);
    }
    engine.rootContext()->setContextProperty(QStringLiteral("thorchShell"), &controller);

    QQmlComponent statusComp(&engine);
    statusComp.loadFromModule(QStringLiteral("org.thorch.bottomshell"), QStringLiteral("StatusBarWindow"));
    if (statusComp.isError()) {
        for (const QQmlError &err : statusComp.errors()) {
            std::fprintf(stderr, "thorch-bottom-shell: %s\n", qPrintable(err.toString()));
        }
        return 1;
    }

    QQmlComponent homeComp(&engine);
    homeComp.loadFromModule(QStringLiteral("org.thorch.bottomshell"), QStringLiteral("HomeDashboardWindow"));
    if (homeComp.isError()) {
        for (const QQmlError &err : homeComp.errors()) {
            std::fprintf(stderr, "thorch-bottom-shell: %s\n", qPrintable(err.toString()));
        }
        return 1;
    }

    QQmlComponent overlayComp(&engine);
    overlayComp.loadFromModule(QStringLiteral("org.thorch.bottomshell"), QStringLiteral("OverlayDrawerWindow"));
    if (overlayComp.isError()) {
        for (const QQmlError &err : overlayComp.errors()) {
            std::fprintf(stderr, "thorch-bottom-shell: %s\n", qPrintable(err.toString()));
        }
        return 1;
    }

    std::unique_ptr<QQuickWindow> barWindow(qobject_cast<QQuickWindow *>(statusComp.create()));
    std::unique_ptr<QQuickWindow> homeWindow(qobject_cast<QQuickWindow *>(homeComp.create()));
    std::unique_ptr<QQuickWindow> overlayWindow(qobject_cast<QQuickWindow *>(overlayComp.create()));
    if (!barWindow || !homeWindow || !overlayWindow) {
        std::fprintf(stderr, "thorch-bottom-shell: failed to create bottom shell windows\n");
        return 1;
    }

    controller.attachWindows(barWindow.get(), homeWindow.get(), overlayWindow.get());
    // Keep QT_WAYLAND_SHELL_INTEGRATION intact for future layer-shell screen hotplugs;
    // child processes launched by ControlBackend strip it via cleanChildEnvironment().
    {
        QProcess proc;
        proc.setProgram(QStringLiteral("/usr/bin/thorch-mousectl"));
        proc.setArguments({QStringLiteral("apply")});
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
        proc.setProcessEnvironment(env);
        proc.startDetached();
    }

    QObject::connect(&app, &QGuiApplication::screenAdded, &controller, [&controller](QScreen *) {
        controller.syncScreens();
    });
    QObject::connect(&app, &QGuiApplication::screenRemoved, &controller, [&controller](QScreen *) {
        QTimer::singleShot(50, &controller, &ShellController::syncScreens);
    });

    return app.exec();
}

#include "main.moc"
