// SPDX-License-Identifier: GPL-3.0-or-later
// src/MemProbe.h: what the dev hook's {"memory": true} reports. The /proc
// texts are parsed by key, the GPU driver's mappings summed by kind, and the
// scene's estimate counts a layer.enabled item's offscreen pass.
//
// Each test names the bug it exists to catch ("Planted-bug:"); it was
// trusted only after failing against that bug planted on purpose.
#include <QImage>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QTemporaryDir>
#include <QtTest>
#include "MemProbe.h"

class TestMemProbe : public QObject
{
    Q_OBJECT

private slots:
    // Planted-bug: a key matched by prefix (RssAnon read for "Rss", or
    // VmRSS taken from VmRSSMax-like lines). Planted-bug: the number
    // read with its unit ("123 kB" fails to parse, the key goes missing).
    void procFieldsByKey()
    {
        const QString status = QStringLiteral("Name:\tharbour-rustrx\nVmHWM:\t  200000 kB\nVmRSS:\t  187360 kB\n"
                                               "RssAnon:\t   60420 kB\nRssFile:\t  125112 kB\nRssShmem:\t 1828 kB\n");
        const QVariantMap f = MemProbe::kbFields(status, { QStringLiteral("VmRSS"), QStringLiteral("RssAnon"), QStringLiteral("RssFile") });
        QCOMPARE(f.size(), 3);
        QCOMPARE(f.value("VmRSS").toLongLong(), 187360LL);
        QCOMPARE(f.value("RssAnon").toLongLong(), 60420LL);
        QCOMPARE(f.value("RssFile").toLongLong(), 125112LL);
        // a kernel without the file: nothing, no zero
        QVERIFY(MemProbe::kbFields(QString(), { QStringLiteral("Pss") }).isEmpty());
    }

    // Planted-bug: every mapping's Rss summed (the head line not
    // recognised, the kind carried on). Planted-bug: the kind kept from
    // the GPU mapping into the next, unnamed one.
    void gpuMappingsByKind()
    {
        const QString smaps = QStringLiteral(
            "5efc600000-5efc700000 rw-s 00000000 00:05 12  /dev/mali0\n"
            "Size:               1024 kB\nRss:                 300 kB\nPss:   300 kB\n"
            "7f00000000-7f00100000 rw-p 00000000 00:00 0 \n"
            "Size:               1024 kB\nRss:                 900 kB\n"
            "7f00100000-7f00200000 rw-s 00000000 00:05 13  /dev/mali0\n"
            "Rss:                  20 kB\n"
            "7f00200000-7f00300000 rw-s 00000000 00:08 14  /dmabuf:\n"
            "Rss:                  64 kB\n"
            "VmFlags: rd wr sh mr mw me ms\n");
        const QVariantMap g = MemProbe::gpuMappedKb(smaps);
        QCOMPARE(g.value("mali").toLongLong(), 320LL);
        QCOMPARE(g.value("dmabuf").toLongLong(), 64LL);
        QCOMPARE(g.value("kgsl").toLongLong(), 0LL);
    }

    // The point of the probe: a layer is seen and sized, a loaded picture
    // counts at its decoded size, hidden items do not count.
    // Planted-bug: layers not counted (the walk stops at the item and
    // never sees the ShaderEffectSource Qt puts beside it). Planted-bug:
    // the picture counted at its item's size, not the decoded one.
    // Planted-bug: hidden subtrees walked. Planted-bug: a layer with an
    // effect missed (Qt hides its ShaderEffectSource; on the C2 every
    // bare picture's layer read 0).
    void sceneCountsLayersAndPictures()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QImage img(40, 30, QImage::Format_ARGB32);
        img.fill(Qt::red);
        const QString file = dir.path() + QStringLiteral("/p.png");
        QVERIFY(img.save(file));
        QQmlEngine engine;
        QQmlComponent c(&engine);
        c.setData(QStringLiteral(
            "import QtQuick 2.6\n"
            "Item {\n"
            "  width: 400; height: 400\n"
            "  Item { width: 100; height: 50; layer.enabled: true\n"
            "    Image { anchors.fill: parent; source: 'file://%1' } }\n"
            "  Item { visible: false; width: 100; height: 100; layer.enabled: true\n"
            "    Image { source: 'file://%1' } }\n"
            "  Item { width: 10; height: 10 }\n"
            "  Item { width: 20; height: 40; layer.enabled: true\n"
            "    layer.effect: ShaderEffect { fragmentShader: 'uniform sampler2D source; varying highp vec2 qt_TexCoord0;"
            " void main() { gl_FragColor = texture2D(source, qt_TexCoord0); }' } }\n"
            "}\n").arg(file).toUtf8(), QUrl());
        QScopedPointer<QObject> o(c.create());
        QVERIFY2(o, qPrintable(c.errorString()));
        QQuickItem *root = qobject_cast<QQuickItem *>(o.data());
        QVERIFY(root);
        const QVariantMap s = MemProbe::sceneFigures(root);
        QCOMPARE(s.value("layers").toInt(), 2);
        QCOMPARE(s.value("layers_kb").toLongLong(), (100LL * 50 + 20 * 40) * 4 / 1024);
        QCOMPARE(s.value("shaders").toInt(), 1);
        QCOMPARE(s.value("pictures").toInt(), 1);
        QCOMPARE(s.value("pictures_kb").toLongLong(), 40LL * 30 * 4 / 1024);
    }

    // the heap figures exist on glibc, and the reading after a trim works
    void heapAndTrim()
    {
        const QVariantMap h = MemProbe::heapFigures();
#ifdef __GLIBC__
        QVERIFY(h.contains("in_use_kb"));
        QVERIFY(h.value("in_use_kb").toLongLong() > 0);
#endif
        MemProbe::trim();
        QVERIFY(MemProbe::processFigures().value("VmRSS").toLongLong() > 0);
    }
};

QTEST_MAIN(TestMemProbe)
#include "tst_memprobe.moc"
