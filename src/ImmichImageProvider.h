#ifndef IMMICHIMAGEPROVIDER_H
#define IMMICHIMAGEPROVIDER_H

#include <QObject>
#include <QPointer>
#include <QQuickAsyncImageProvider>
#include <QQuickImageResponse>
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QCache>
#include <QImage>
#include <QMutex>
#include <QTimer>

class ImmichImageProvider;

class ImmichImageResponse : public QQuickImageResponse
{
    Q_OBJECT
public:
    ImmichImageResponse(const QNetworkRequest &request, const QString &cacheKey,
                        const QSize &requestedSize, ImmichImageProvider *provider);
    ImmichImageResponse(const QString &localPath, const QString &cacheKey,
                        const QSize &requestedSize, ImmichImageProvider *provider,
                        bool squareCrop = false);
    explicit ImmichImageResponse(const QImage &image);
    ~ImmichImageResponse();

    QQuickTextureFactory *textureFactory() const override;
    QString errorString() const override;
    void cancel() override;

    Q_INVOKABLE void emitFinished();

private slots:
    void onLocalDecoded(const QImage &image, bool ok);

private:
    void onFinished();

    QNetworkAccessManager m_nam; // created in the pixmap reader thread; requests run there
    QNetworkReply *m_reply;
    QTimer *m_timer;
    QImage m_image;
    QString m_error;
    QString m_cacheKey;
    QSize m_requestedSize;
    QPointer<ImmichImageProvider> m_provider;
    bool m_finished;
};

class ImmichImageProvider : public QObject, public QQuickAsyncImageProvider
{
    Q_OBJECT
public:
    ImmichImageProvider();

    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

    QImage cachedImage(const QString &key);
    void storeImage(const QString &key, const QImage &image, int cost);

    Q_INVOKABLE int cacheSizeBytes() const;
    Q_INVOKABLE void clearCache();

private:
    QCache<QString, QImage> m_cache;
    mutable QMutex m_cacheMutex;
};

#endif // IMMICHIMAGEPROVIDER_H
