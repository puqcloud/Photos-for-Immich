#ifndef BACKUPENGINE_H
#define BACKUPENGINE_H

#include <QObject>
#include <QNetworkAccessManager>
#include <QVariantList>
#include <QStringList>
#include <QJSValue>

class QNetworkReply;

class BackupEngine : public QObject
{
    Q_OBJECT
public:
    explicit BackupEngine(QObject *parent = nullptr);

    Q_INVOKABLE QString picturesPath();
    Q_INVOKABLE QString assetDateIso(const QString &fileName, double mtimeSec) const;
    Q_INVOKABLE QString cacheMediaForPlayback(const QString &srcPath);
    Q_INVOKABLE QString mediaDimensions(const QString &srcPath) const;
    Q_INVOKABLE void downloadMediaForPlayback(const QString &url, const QString &destName);
    Q_INVOKABLE QString mediaProxyUrl(const QString &url);
    Q_INVOKABLE void mediaProxyShutdown();
    Q_INVOKABLE void scanMedia();
    Q_INVOKABLE void hashFiles(const QStringList &paths);
    Q_INVOKABLE void uploadAsset(const QString &serverUrl, const QString &token,
                                 const QString &filePath, const QString &createdAt,
                                 const QString &modifiedAt, const QString &checksum);
    Q_INVOKABLE void cancelUpload();
    Q_INVOKABLE QStringList deleteLocalFiles(const QStringList &paths);

    // QML XMLHttpRequest drops the body of DELETE requests on Qt 5.12, so
    // deletes that need a JSON body go through this bridge. The callback
    // receives (ok, httpStatus, responseBodyText).
    Q_INVOKABLE void httpDeleteJson(const QString &url, const QString &token,
                                    const QString &jsonBody, QJSValue callback);

signals:
    void mediaScanFinished(const QVariantList &folders);
    void hashProgress(int done, int total);
    void hashFinished(const QString &path, const QString &checksum);
    void hashingDone();
    void uploadProgress(const QString &filePath, qint64 sentBytes, qint64 totalBytes);
    void uploadFinished(const QString &filePath, bool success, int httpStatus,
                        const QString &status, const QString &assetId, const QString &errorMessage);
    void mediaDownloaded(const QString &url, const QString &filePath, bool success, const QString &error);
    void mediaDownloadProgress(const QString &url, qint64 received, qint64 total);

private slots:
    void onHashTaskDone(const QString &path, const QString &checksum);
    void onScanTaskDone(const QVariantList &folders);

private:
    QNetworkAccessManager *m_nam;
    QNetworkReply *m_reply;
    QObject *m_mediaProxy;
    QString m_currentUploadPath;
    bool m_stopRequested;
    int m_hashPending;
    int m_hashTotal;
};

#endif // BACKUPENGINE_H
