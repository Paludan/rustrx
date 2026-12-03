// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_CAMERASIZES_H
#define RUSTRX_CAMERASIZES_H

#include <QList>
#include <QSize>
#include <QtMath>

// The camera page's video sizes (0.8.9), picked as Jolla's camera picks
// them (com.jolla.camera, CaptureView.qml: _pickResolution and
// _pickViewfinderResolution) from the sizes the camera offers: QtMultimedia
// gives them without com.jolla.camera (Rustrx::wideSizes).
namespace CameraSizes {

// within this of 16:9 counts as 16:9 (stock's 0.05: the jp26 offers
// 1920x1088 for video, not 1920x1080)
inline bool wide(const QSize &s)
{
    return s.width() > 0 && s.height() > 0 && qAbs(16.0 / 9.0 - double(s.width()) / s.height()) < 0.05;
}

// the largest 16:9 size (by pixels, the first of equals); invalid when
// there is none, which leaves the camera's own choice
inline QSize largestWide(const QList<QSize> &sizes)
{
    QSize best;
    qint64 pixels = 0;
    for (const QSize &s : sizes) {
        if (wide(s) && qint64(s.width()) * s.height() > pixels) {
            pixels = qint64(s.width()) * s.height();
            best = s;
        }
    }
    return best;
}

// the viewfinder: the screen's width high and 16:9 wide where offered
// (the picture drawn 1:1 in landscape), else the largest 16:9 one
inline QSize viewfinderWide(const QList<QSize> &sizes, int screenWidth)
{
    const QSize screen(qRound(screenWidth * 16.0 / 9.0), screenWidth);
    return sizes.contains(screen) ? screen : largestWide(sizes);
}

} // namespace CameraSizes

#endif
