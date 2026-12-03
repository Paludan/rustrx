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
#include "VideoFrames.h"
#include "Keys.h"

#include <QAbstractVideoSurface>
#include <QDebug>
#include <QVideoSurfaceFormat>

#include <cstring>
#include <gst/gst.h>
#include <gst/video/video.h>

VideoFrames::VideoFrames(QObject *parent) : QObject(parent)
{
    m_idle.setSingleShot(true);
    m_idle.setInterval(Keys::kVoipVideoIdleMs);
    connect(&m_idle, &QTimer::timeout, this, [this]() {
        if (m_active) {
            m_active = false;
            emit activeChanged();
        }
    });
}

VideoFrames::~VideoFrames()
{
    if (m_surface && m_surface->isActive())
        m_surface->stop();
}

void VideoFrames::setVideoSurface(QAbstractVideoSurface *surface)
{
    if (surface == m_surface)
        return;
    if (m_surface && m_surface->isActive())
        m_surface->stop();
    m_surface = surface;
}

void VideoFrames::packI420(const unsigned char *const planes[3], const int strides[3], int width, int height,
                           unsigned char *dst)
{
    const int s = packedStride(width), h = packedHeight(height);
    const int cw = (width + 1) / 2, cs = s / 2, ch = h / 2;
    unsigned char *out = dst;
    for (int y = 0; y < h; ++y, out += s) {
        std::memcpy(out, planes[0] + y * strides[0], size_t(width));
        std::memset(out + width, 0, size_t(s - width));
    }
    for (int p = 1; p < 3; ++p) {
        for (int y = 0; y < ch; ++y, out += cs) {
            std::memcpy(out, planes[p] + y * strides[p], size_t(cw));
            std::memset(out + cw, 128, size_t(cs - cw));
        }
    }
}

void VideoFrames::push(GstSample *sample)
{
    GstCaps *caps = gst_sample_get_caps(sample);
    GstBuffer *buf = gst_sample_get_buffer(sample);
    GstVideoInfo info;
    if (!caps || !buf || !gst_video_info_from_caps(&info, caps) || GST_VIDEO_INFO_FORMAT(&info) != GST_VIDEO_FORMAT_I420)
        return;
    const int w = GST_VIDEO_INFO_WIDTH(&info), h = GST_VIDEO_INFO_HEIGHT(&info);
    if (w < 2 || h < 2)
        return;
    GstVideoFrame in;
    if (!gst_video_frame_map(&in, &info, buf, GST_MAP_READ))
        return;
    QVideoFrame frame(packedBytes(w, h), QSize(w, packedHeight(h)), packedStride(w),
                      QVideoFrame::Format_YUV420P);
    if (frame.map(QAbstractVideoBuffer::WriteOnly)) {
        const unsigned char *planes[3];
        int strides[3];
        for (int p = 0; p < 3; ++p) {
            planes[p] = static_cast<const unsigned char *>(GST_VIDEO_FRAME_PLANE_DATA(&in, p));
            strides[p] = GST_VIDEO_FRAME_PLANE_STRIDE(&in, p);
        }
        packI420(planes, strides, w, h, frame.bits());
        frame.unmap();
    }
    gst_video_frame_unmap(&in);
    m_frames.ref();
    QMutexLocker lock(&m_lock);
    m_latest = frame;
    if (!m_queued) {
        m_queued = true;
        QMetaObject::invokeMethod(this, "show", Qt::QueuedConnection);
    }
}

void VideoFrames::show()
{
    QVideoFrame frame;
    {
        QMutexLocker lock(&m_lock);
        frame = m_latest;
        m_latest = QVideoFrame();
        m_queued = false;
    }
    if (!frame.isValid())
        return;
    m_idle.start();
    if (!m_active) {
        m_active = true;
        emit activeChanged();
    }
    if (!m_surface)
        return;
    // the surface's YUV420P assumes the luma stride as the line width; the
    // padding past the picture is cut off by the size
    if (!m_surface->isActive() || m_surface->surfaceFormat().frameSize() != frame.size()) {
        if (m_surface->isActive())
            m_surface->stop();
        QVideoSurfaceFormat format(frame.size(), QVideoFrame::Format_YUV420P);
        if (!m_surface->start(format)) {
            qWarning() << "video: the surface takes no YUV420P" << frame.size();
            return;
        }
    }
    m_surface->present(frame);
}

void VideoFrames::clear()
{
    {
        QMutexLocker lock(&m_lock);
        m_latest = QVideoFrame();
    }
    m_frames.store(0);
    m_idle.stop();
    if (m_surface && m_surface->isActive())
        m_surface->stop();
    if (m_active) {
        m_active = false;
        emit activeChanged();
    }
}
