// KWin's blur behind pure-QML app windows (KDE Connect). Kvantum asks for it only on widget windows,
// so a Kirigami app wears the scheme's translucent surfaces with whatever is behind it read straight
// through. Loaded per application: QT_QPA_GENERIC_PLUGINS=aetherglass (install/install-apps.sh).
#include <QEvent>
#include <QGenericPlugin>
#include <QGuiApplication>
#include <QWindow>
#include <KWindowEffects>

class Glass : public QObject {
public:
    Glass() { qGuiApp->installEventFilter(this); }
    bool eventFilter(QObject *o, QEvent *e) override {
        // Expose, not Show: the wayland surface the request is made on exists by then.
        if (e->type() == QEvent::Expose && o->isWindowType() && o->inherits("QQuickWindow")) {
            auto *w = static_cast<QWindow *>(o);
            if (w->isExposed() && (w->type() == Qt::Window || w->type() == Qt::Dialog))
                KWindowEffects::enableBlurBehind(w, true);
        }
        return false;
    }
};

class GlassPlugin : public QGenericPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QGenericPluginFactoryInterface_iid FILE "aetherglass.json")
public:
    QObject *create(const QString &key, const QString &) override {
        if (key.compare(QLatin1String("aetherglass"), Qt::CaseInsensitive) != 0)
            return nullptr;
        qunsetenv("QT_QPA_GENERIC_PLUGINS"); // what the app launches is not ours to dress
        return new Glass;
    }
};

#include "aetherglass.moc"
