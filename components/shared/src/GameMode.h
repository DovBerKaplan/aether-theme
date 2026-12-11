#pragma once

#include <QDBusConnection>
#include <QFile>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QStandardPaths>
#include <QWindow>

// Follows the game mode (system/aether-game-mode): while a Steam game runs the daemon announces
// org.aether.GameMode1.Changed(b) on /GameMode. Windows given to watch() - the console, which has
// no business on screen mid-game - hide meanwhile and come back as they were; `active` is exposed
// to QML (context property "gameMode") so the bar and the dock can turn their glass clearer.
// A component that starts mid-game reads the daemon's state file to catch up.
class GameMode : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)
public:
    static GameMode *instance()
    {
        static GameMode *mode = new GameMode;
        return mode;
    }
    void watch(QWindow *window)
    {
        m_windows.append(window);
        if (m_active && window->isVisible()) {
            m_hidden.append(window);
            window->hide();
        }
    }
    bool active() const { return m_active; }

Q_SIGNALS:
    void activeChanged(bool active);

private Q_SLOTS:
    void onChanged(bool active)
    {
        if (active == m_active) {
            return;
        }
        m_active = active;
        if (active) {
            m_hidden.clear();
            for (const auto &w : std::as_const(m_windows)) {
                if (w && w->isVisible()) {
                    m_hidden.append(w);
                    w->hide();
                }
            }
        } else {
            for (const auto &w : std::as_const(m_hidden)) {
                if (w) {
                    w->show();
                }
            }
            m_hidden.clear();
        }
        Q_EMIT activeChanged(active);
    }

private:
    GameMode()
    {
        const QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        m_active = QFile::exists(runtime + QStringLiteral("/aether-game-mode.state"));
        QDBusConnection::sessionBus().connect(QString(), QStringLiteral("/GameMode"), QStringLiteral("org.aether.GameMode1"),
                                              QStringLiteral("Changed"), this, SLOT(onChanged(bool)));
    }
    QList<QPointer<QWindow>> m_windows;
    QList<QPointer<QWindow>> m_hidden;
    bool m_active = false;
};
