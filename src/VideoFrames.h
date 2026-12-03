/*
 * Copyright (C) 2026 - Timo Könnecke <github.com/moWerk>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
#pragma once

#include <QAtomicInt>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QVideoFrame>

#include <QAbstractVideoSurface>
typedef struct _GstSample GstSample;

// A call's video (the far end's, or our own camera's preview) as a
// VideoOutput's source: QtMultimedia's VideoOutput takes any object with a
// videoSurface property and hands it its surface. Frames come from an
// appsink (I420) on GStreamer's threads; only the newest is kept and it is
// shown on this thread, so a slow screen drops frames instead of queueing
// them. Sailfish OS has no qmlglsink; the surface's own YUV shader does the
// colour conversion on the GPU.
class VideoFrames : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QAbstractVideoSurface *videoSurface READ videoSurface WRITE setVideoSurface)
    // a frame came in the last moment (kVoipVideoIdleMs): the far end sends
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)

public:
    explicit VideoFrames(QObject *parent = nullptr);
    ~VideoFrames() override;

    QAbstractVideoSurface *videoSurface() const { return m_surface; }
    void setVideoSurface(QAbstractVideoSurface *surface);
    bool active() const { return m_active; }
    // frames taken in since the last clear() (tests, the log)
    int frames() const { return m_frames.load(); }

    // any thread: an appsink's I420 sample
    void push(GstSample *sample);
    // the call ended or the stream went: nothing shown, inactive
    void clear();

    // I420 planes (any strides) packed as QVideoFrame's YUV420P wants them
    // in one buffer: the luma stride the width rounded up to 8, the chroma
    // planes half that, an odd last row dropped. dst holds packedBytes().
    static int packedStride(int width) { return (width + 7) & ~7; }
    static int packedHeight(int height) { return height & ~1; }
    static int packedBytes(int width, int height)
    {
        const int s = packedStride(width), h = packedHeight(height);
        return s * h + 2 * (s / 2) * (h / 2);
    }
    static void packI420(const unsigned char *const planes[3], const int strides[3], int width, int height,
                         unsigned char *dst);

signals:
    void activeChanged();

private slots:
    void show();

private:
    QPointer<QAbstractVideoSurface> m_surface;
    QMutex m_lock;
    QVideoFrame m_latest;
    bool m_queued = false;
    bool m_active = false;
    QAtomicInt m_frames;
    QTimer m_idle;
};
