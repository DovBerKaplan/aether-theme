#pragma once

#include <QDBusConnection>
#include <QDBusServiceWatcher>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QWindow>

// Steps aside while Aether Spectacle's capture screen is up. The island, the dock and the console
// are layer-shell surfaces on the Overlay layer, above every full-screen window - Spectacle's
// capture screen included: their edge reveals fired under a selection drag and, once open, they
// took the keyboard, so Escape no longer cancelled the capture. The fork says when its capture
// screen shows and hides (org.aether.Capture1.Changed(b) on /Capture, any sender); the watched
// windows hide meanwhile and come back as they were. Should Spectacle die mid-capture, its bus
// name going away brings them back as well.
class CaptureGuard : public QObject
{
    Q_OBJECT
public:
    static CaptureGuard *instance()
    {
        static CaptureGuard *guard = new CaptureGuard;
        return guard;
    }
    void watch(QWindow *window) { m_windows.append(window); }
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
    CaptureGuard()
    {
        auto bus = QDBusConnection::sessionBus();
        bus.connect(QString(), QStringLiteral("/Capture"), QStringLiteral("org.aether.Capture1"), QStringLiteral("Changed"),
                    this, SLOT(onChanged(bool)));
        auto *watcher = new QDBusServiceWatcher(QStringLiteral("org.kde.Spectacle"), bus,
                                                QDBusServiceWatcher::WatchForUnregistration, this);
        connect(watcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] { onChanged(false); });
    }
    QList<QPointer<QWindow>> m_windows;
    QList<QPointer<QWindow>> m_hidden;
    bool m_active = false;
};
