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
#include "CallTone.h"
#include "GstGuard.h"

#include <QDebug>

#include <gst/gst.h>

static QByteArray s_testSink;

void CallTone::setTestSink(const char *factory)
{
    s_testSink = factory ? QByteArray(factory) : QByteArray();
}

CallTone::CallTone(QObject *parent)
    : QObject(parent)
{
    connect(this, &CallTone::ended, this, &CallTone::pauseAtEnd, Qt::QueuedConnection);
}

// the end reached: paused, so the stream is corked until the next cycle
void CallTone::pauseAtEnd()
{
    if (m_pipe)
        gst_element_set_state(m_pipe, GST_STATE_PAUSED);
}

static GstBusSyncReply onBus(GstBus *, GstMessage *m, gpointer self)
{
    if (GST_MESSAGE_TYPE(m) == GST_MESSAGE_EOS)
        emit static_cast<CallTone *>(self)->ended();
    return GST_BUS_PASS;
}

CallTone::~CallTone()
{
    drop();
}

void CallTone::setSource(const QUrl &source)
{
    if (source == m_source)
        return;
    m_source = source;
    drop();
    emit sourceChanged();
}

void CallTone::drop()
{
    if (!m_pipe)
        return;
    gst_element_set_state(m_pipe, GST_STATE_NULL);
    GstBus *bus = gst_element_get_bus(m_pipe);
    gst_bus_set_sync_handler(bus, nullptr, nullptr, nullptr);
    gst_object_unref(bus);
    gst_object_unref(m_pipe);
    m_pipe = nullptr;
}

// filesrc ! wavparse ! audioconvert ! audioresample ! pulsesink, the sink
// with the call's role and no volume of its own (stream restore's for
// the role, as the SoundEffect had)
bool CallTone::make()
{
    const QString file = m_source.isLocalFile() ? m_source.toLocalFile() : m_source.toString();
    if (file.isEmpty())
        return false;
    GstGuard::start();
    GstElement *pipe = gst_pipeline_new("calltone");
    GstElement *src = gst_element_factory_make("filesrc", nullptr);
    GstElement *parse = gst_element_factory_make("wavparse", nullptr);
    GstElement *convert = gst_element_factory_make("audioconvert", nullptr);
    GstElement *resample = gst_element_factory_make("audioresample", nullptr);
    GstElement *sink = gst_element_factory_make(s_testSink.isEmpty() ? "pulsesink" : s_testSink.constData(), "sink");
    if (!pipe || !src || !parse || !convert || !resample || !sink) {
        qWarning() << "calltone: an element is missing";
        for (GstElement *e : { pipe, src, parse, convert, resample, sink })
            if (e)
                gst_object_unref(gst_object_ref_sink(e));
        return false;
    }
    g_object_set(src, "location", file.toUtf8().constData(), nullptr);
    if (g_object_class_find_property(G_OBJECT_GET_CLASS(sink), "stream-properties")) {
        GstStructure *props = gst_structure_new("props", "media.role", G_TYPE_STRING, "phone", nullptr);
        g_object_set(sink, "stream-properties", props, nullptr);
        gst_structure_free(props);
    }
    gst_bin_add_many(GST_BIN(pipe), src, parse, convert, resample, sink, nullptr);
    if (!gst_element_link_many(src, parse, convert, resample, sink, nullptr)) {
        qWarning() << "calltone: cannot link";
        gst_object_unref(gst_object_ref_sink(pipe));
        return false;
    }
    m_pipe = GST_ELEMENT(gst_object_ref_sink(pipe));
    GstBus *bus = gst_element_get_bus(m_pipe);
    gst_bus_set_sync_handler(bus, &onBus, this, nullptr);
    gst_object_unref(bus);
    return true;
}

void CallTone::play()
{
    if (!m_pipe) {
        if (!make())
            return;
    } else {
        // what went wrong since the last time, once; the rest dropped
        GstBus *bus = gst_element_get_bus(m_pipe);
        while (GstMessage *m = gst_bus_pop(bus)) {
            if (GST_MESSAGE_TYPE(m) == GST_MESSAGE_ERROR) {
                GError *err = nullptr;
                gst_message_parse_error(m, &err, nullptr);
                qWarning() << "calltone:" << (err ? err->message : "error");
                g_clear_error(&err);
            }
            gst_message_unref(m);
        }
        gst_object_unref(bus);
        // from the start again (paused at its end, or still playing; one
        // made and not played yet starts from the start anyway)
        GstState state = GST_STATE_NULL;
        gst_element_get_state(m_pipe, &state, nullptr, 0);
        if (state >= GST_STATE_PAUSED
                && !gst_element_seek_simple(m_pipe, GST_FORMAT_TIME,
                                            GstSeekFlags(GST_SEEK_FLAG_FLUSH | GST_SEEK_FLAG_ACCURATE), 0)) {
            drop();
            if (!make())
                return;
        }
    }
    if (gst_element_set_state(m_pipe, GST_STATE_PLAYING) == GST_STATE_CHANGE_FAILURE) {
        qWarning() << "calltone: cannot play" << m_source;
        drop();
    }
}
