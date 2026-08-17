#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickView>
#include <QQmlContext>
#include "ImmichImageProvider.h"
#include "BackupEngine.h"

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    app.setApplicationName("photos-for-immich.puqsoftware");

    QQuickView view;
    view.setResizeMode(QQuickView::SizeRootObjectToView);

    // Async image provider (ownership is transferred to the engine)
    ImmichImageProvider *imageProvider = new ImmichImageProvider;
    view.engine()->addImageProvider(QLatin1String("immich"), imageProvider);
    view.rootContext()->setContextProperty("immichImageCache", imageProvider);

    // Backup engine (folder scan, checksum hashing, asset uploads)
    view.rootContext()->setContextProperty("backupEngine", new BackupEngine(&view));

    QString qmlPath = app.applicationDirPath() + "/qml/Main.qml";
    view.setSource(QUrl::fromLocalFile(qmlPath));
    view.show();

    return app.exec();
}
