// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUSTRX_MEMPROBE_H
#define RUSTRX_MEMPROBE_H

#include <QFile>
#include <QQuickItem>
#include <QSize>
#include <QtMath>
#include <QString>
#include <QVariantMap>
#include <QVector>
#ifdef __GLIBC__
#include <malloc.h>
#endif

// What the dev hook's {"memory": true} reports (Rustrx::dev): the
// process's memory from /proc/self, the GPU driver's mappings, and an
// estimate of the textures the window's items hold. For measuring on the
// phones (the 0.8.8 memory leftovers: a layer per bare picture, malloc_trim).
namespace MemProbe {

// "\t  123 kB": 123 (tabs in status, spaces in smaps)
inline qlonglong firstNumber(const QStringRef &text, bool *ok = nullptr)
{
    return text.toString().simplified().section(QLatin1Char(' '), 0, 0).toLongLong(ok);
}

// the kB figures of a /proc "Key:   123 kB" text, for the keys asked
inline QVariantMap kbFields(const QString &text, const QStringList &keys)
{
    QVariantMap out;
    for (const QStringRef &line : text.splitRef(QLatin1Char('\n'))) {
        const int colon = line.indexOf(QLatin1Char(':'));
        if (colon <= 0)
            continue;
        const QString key = line.left(colon).toString();
        if (!keys.contains(key))
            continue;
        bool ok = false;
        const qlonglong kb = firstNumber(line.mid(colon + 1), &ok);
        if (ok)
            out.insert(key, kb);
    }
    return out;
}

// the kB resident in mappings of the GPU driver and graphics buffers, by
// kind, from a /proc/self/smaps text. Only what the CPU maps shows here
// (Mali's /dev/mali0, Adreno's /dev/kgsl-3d0, DRM, dma-buf, gralloc):
// textures the driver keeps to itself do not; the scene's estimate below
// counts those
inline QVariantMap gpuMappedKb(const QString &smaps)
{
    static const QList<QPair<QString, QString>> kinds{
        { QStringLiteral("/dev/mali"), QStringLiteral("mali") },
        { QStringLiteral("/dev/kgsl"), QStringLiteral("kgsl") },
        { QStringLiteral("/dev/dri"), QStringLiteral("dri") },
        { QStringLiteral("dmabuf"), QStringLiteral("dmabuf") },
        { QStringLiteral("gralloc"), QStringLiteral("gralloc") },
    };
    QVariantMap out;
    for (const auto &k : kinds)
        out.insert(k.second, 0);
    QString kind;
    for (const QStringRef &line : smaps.splitRef(QLatin1Char('\n'))) {
        if (line.isEmpty())
            continue;
        // a mapping's head: "start-end perms offset dev inode [name]"
        if (line.at(0).isDigit() || (line.at(0) >= QLatin1Char('a') && line.at(0) <= QLatin1Char('f'))) {
            const int dash = line.indexOf(QLatin1Char('-'));
            if (dash > 0 && dash < line.indexOf(QLatin1Char(' '))) {
                kind.clear();
                for (const auto &k : kinds)
                    if (line.contains(k.first))
                        kind = k.second;
                continue;
            }
        }
        if (!kind.isEmpty() && line.startsWith(QLatin1String("Rss:"))) {
            out[kind] = out.value(kind).toLongLong() + firstNumber(line.mid(4));
        }
    }
    return out;
}

// a /proc file (no size: read to its end), or "" where the kernel has none
inline QString readProc(const char *path)
{
    QFile f(QString::fromLatin1(path));
    if (!f.open(QIODevice::ReadOnly))
        return QString();
    return QString::fromLatin1(f.readAll());
}

// The textures the shown items hold, estimated from their sizes (4 bytes
// a pixel): every loaded picture (Image, AnimatedImage, Silica's
// HighlightImage) at its decoded size, and every offscreen pass (an item
// with layer.enabled makes a ShaderEffectSource beside it; explicit ones
// count too) at its texture size. Hidden items are left out (a layer
// counts while its item shows). An estimate:
// one picture shown twice shares its texture, and small ones share Qt's atlas.
struct Scene {
    int items = 0;
    int pictures = 0;
    qint64 picturePixels = 0;
    int layers = 0;
    qint64 layerPixels = 0;
    int shaders = 0;
};

inline void walk(QQuickItem *item, Scene &s)
{
    if (!item)
        return;
    // a layer with an effect hides its ShaderEffectSource (the effect
    // draws it), so a source counts by its item's visibility, not its own
    const bool source = item->inherits("QQuickShaderEffectSource");
    QQuickItem *sourceItem = source ? qobject_cast<QQuickItem *>(item->property("sourceItem").value<QObject *>()) : nullptr;
    if (!item->isVisible() && !(sourceItem && sourceItem->isVisible()))
        return;
    ++s.items;
    if (item->inherits("QQuickImageBase")) {
        // Image.Ready is 1
        if (item->property("status").toInt() == 1) {
            ++s.pictures;
            s.picturePixels += qint64(item->implicitWidth()) * qint64(item->implicitHeight());
        }
    } else if (source) {
        ++s.layers;
        QSize size = item->property("textureSize").toSize();
        if (size.isEmpty() && sourceItem)
            size = QSize(qCeil(sourceItem->width()), qCeil(sourceItem->height()));
        s.layerPixels += qint64(size.width()) * qint64(size.height());
    } else if (item->inherits("QQuickShaderEffect")) {
        ++s.shaders;
    }
    for (QQuickItem *child : item->childItems())
        walk(child, s);
}

inline QVariantMap sceneFigures(QQuickItem *root)
{
    Scene s;
    walk(root, s);
    QVariantMap out;
    out.insert(QStringLiteral("items"), s.items);
    out.insert(QStringLiteral("pictures"), s.pictures);
    out.insert(QStringLiteral("pictures_kb"), s.picturePixels * 4 / 1024);
    out.insert(QStringLiteral("layers"), s.layers);
    out.insert(QStringLiteral("layers_kb"), s.layerPixels * 4 / 1024);
    out.insert(QStringLiteral("shaders"), s.shaders);
    return out;
}

// the process's figures now: VmRSS, RssAnon, RssFile (status), Pss and
// Private_Dirty (smaps_rollup, where the kernel has it), the GPU mappings
inline QVariantMap processFigures()
{
    QVariantMap out = kbFields(readProc("/proc/self/status"),
                               { QStringLiteral("VmRSS"), QStringLiteral("RssAnon"), QStringLiteral("RssFile") });
    const QVariantMap rollup = kbFields(readProc("/proc/self/smaps_rollup"),
                                        { QStringLiteral("Pss"), QStringLiteral("Private_Dirty") });
    for (auto it = rollup.cbegin(); it != rollup.cend(); ++it)
        out.insert(it.key(), it.value());
    out.insert(QStringLiteral("gpu_mapped_kb"), gpuMappedKb(readProc("/proc/self/smaps")));
    return out;
}

// glibc's heap over all arenas, in kB: held from the system (arena,
// mmapped), in use, free inside it, and the free top malloc_trim gives
// back without walking the bins
inline QVariantMap heapFigures()
{
    QVariantMap out;
#ifdef __GLIBC__
    // mallinfo2 is glibc 2.33; the phones' glibc is older
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
    const struct mallinfo m = mallinfo();
#pragma GCC diagnostic pop
    out.insert(QStringLiteral("arena_kb"), qlonglong(unsigned(m.arena)) / 1024);
    out.insert(QStringLiteral("mmapped_kb"), qlonglong(unsigned(m.hblkhd)) / 1024);
    out.insert(QStringLiteral("in_use_kb"), qlonglong(unsigned(m.uordblks)) / 1024);
    out.insert(QStringLiteral("free_kb"), qlonglong(unsigned(m.fordblks)) / 1024);
    out.insert(QStringLiteral("top_kb"), qlonglong(unsigned(m.keepcost)) / 1024);
#endif
    return out;
}

// malloc_trim(0): every arena's free pages back to the system; true when
// some memory was released
inline bool trim()
{
#ifdef __GLIBC__
    return malloc_trim(0) != 0;
#else
    return false;
#endif
}

}

#endif
