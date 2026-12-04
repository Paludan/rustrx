// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_GSTGUARD_H
#define RUSTRX_GSTGUARD_H

#include "Perf.h"

#include <QByteArray>
#include <QDebug>
#include <QElapsedTimer>
#include <QtGlobal>

#include <gst/gst.h>

// Received audio and video must not make GStreamer fetch from the network:
// a "voice message" that is an HLS or DASH playlist (typefound by content,
// whatever its name) had playbin's adaptive demuxers load every address in
// it (audit 0.8.4 UC4). Their rank goes to none in this process, so
// autoplugging never picks them and such a file fails as any unplayable
// one does. Nothing Rustrx plays needs them; webrtcbin neither.
namespace GstGuard {

static const char *const kPlaylistDemuxers[] = {
    "hlsdemux", "hlsdemux2", "dashdemux", "dashdemux2", "mssdemux", "mssdemux2"
};

// GST_PLUGIN_FEATURE_RANK, read by gst_init (GStreamer 1.18 and later):
// set in main() before anything starts GStreamer, so it holds for
// QtMultimedia's own lazy start too, without starting it here (perf: gst)
inline void setEnvironment()
{
    QByteArray ranks;
    for (const char *name : kPlaylistDemuxers)
        ranks += (ranks.isEmpty() ? "" : ",") + QByteArray(name) + ":NONE";
    const QByteArray before = qgetenv("GST_PLUGIN_FEATURE_RANK");
    qputenv("GST_PLUGIN_FEATURE_RANK", before.isEmpty() ? ranks : before + ',' + ranks);
}

// the same through the registry, once GStreamer is up (for a GStreamer
// that ignores the variable); how many there were
inline int demote()
{
    int demoted = 0;
    for (const char *name : kPlaylistDemuxers) {
        if (GstPluginFeature *f = gst_registry_lookup_feature(gst_registry_get(), name)) {
            gst_plugin_feature_set_rank(f, GST_RANK_NONE);
            gst_object_unref(f);
            ++demoted;
        }
    }
    return demoted;
}

// GStreamer at first use, not at every start (it read its registry and
// checked every plugin before the window came, in every process): the
// call and the voice recorder; started by QtMultimedia before, its ranks
// are set again all the same
inline void start()
{
    if (gst_is_initialized()) {
        demote();
        return;
    }
    QElapsedTimer t;
    t.start();
    gst_init(nullptr, nullptr);
    demote();
    qInfo().noquote() << "gst: set up in" << t.elapsed() << "ms";
    Perf::mark("gst", -1, QStringLiteral("ms=%1").arg(t.elapsed()));
}

// H.264 the phones' hardware decoder stalls on (Mp4::needsSoftwareH264):
// droidvdec's rank down while such a video plays, so the player's
// decodebin3 (QtMultimedia's playbin3) takes GStreamer's own avdec_h264,
// and back when it is done. In this process only the video page plays
// such files (the call names its decoders). Without droidvdec (mainline,
// the tests) it does nothing.
inline void softwareVideo(bool on)
{
    static int saved = -1;
    if (on == (saved >= 0))
        return;
    if (on)
        start();
    GstPluginFeature *f = gst_registry_lookup_feature(gst_registry_get(), "droidvdec");
    if (!f)
        return;
    if (on) {
        saved = int(gst_plugin_feature_get_rank(f));
        gst_plugin_feature_set_rank(f, GST_RANK_NONE);
    } else {
        gst_plugin_feature_set_rank(f, guint(saved));
        saved = -1;
    }
    qInfo() << "gst: the hardware video decoder" << (on ? "set aside for software decoding" : "back");
    gst_object_unref(f);
}

} // namespace GstGuard

#endif
