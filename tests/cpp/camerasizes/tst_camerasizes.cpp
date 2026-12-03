// SPDX-License-Identifier: GPL-3.0-or-later
// The camera page's 16:9 video sizes (CameraSizes.h, 0.8.9), against the
// lists the two test phones' cameras offer (measured 12-03 through
// QtMultimedia): the largest 16:9 for the recording, the screen-wide 16:9
// one for the viewfinder where it is offered (C2: 720 wide; jp26: 1032).
//
// Each test names the bug it exists to catch ("Planted-bug:"); it was
// trusted only after failing against that bug planted on purpose.

#include "CameraSizes.h"

#include <QtTest>

namespace {

QList<QSize> sizes(const char *text)
{
    QList<QSize> out;
    for (const QString &s : QString::fromLatin1(text).split(' ', QString::SkipEmptyParts)) {
        const QStringList wh = s.split('x');
        out << QSize(wh.at(0).toInt(), wh.at(1).toInt());
    }
    return out;
}

// the C2's back camera: video and viewfinder
const char *c2Video = "176x144 320x144 240x240 320x240 352x288 640x480 720x480 800x600 720x720 1600x720 "
                      "1440x1080 1920x960 1600x1200 1920x1080";
const char *c2View = "176x144 256x144 288x144 320x144 240x240 320x240 352x288 640x480 720x480 800x600 720x720 "
                     "960x720 1280x720 1600x720 1440x1080 1920x960 1600x1200 1920x1080";
// the jp26's back camera
const char *jpVideo = "176x144 192x144 320x240 352x288 480x320 640x360 640x480 720x480 720x720 960x720 1600x720 "
                      "1280x960 1440x1080 1600x1200 1920x1088 1920x1440 2560x1440";
const char *jpView = "160x96 192x108 176x144 192x144 320x240 352x288 480x320 640x360 640x480 720x480 720x720 960x720 "
                     "1080x720 1280x720 1440x720 1520x720 1560x720 1600x720 1280x960 1440x1080 1440x1088 1600x1200 "
                     "1920x1080 1920x1088 1920x1440 2560x1440";

} // namespace

class TestCameraSizes : public QObject
{
    Q_OBJECT
private slots:
    // Planted-bug: the largest by pixels whatever the shape (the C2 would
    // record 1600x1200, 4:3, as its default did; the jp26 1920x1440).
    // Planted-bug: the ratio compared exactly (the jp26's 1920x1088 and
    // a 1920x1080-less list would give nothing).
    void largestWide()
    {
        QCOMPARE(CameraSizes::largestWide(sizes(c2Video)), QSize(1920, 1080));
        QCOMPARE(CameraSizes::largestWide(sizes(jpVideo)), QSize(2560, 1440));
        QCOMPARE(CameraSizes::largestWide(sizes("640x480 1920x1088 1600x1200")), QSize(1920, 1088));
        // none offered: the camera's own choice
        QVERIFY(!CameraSizes::largestWide(sizes("640x480 1600x1200")).isValid());
        QVERIFY(!CameraSizes::largestWide({}).isValid());
    }

    // Planted-bug: the screen's size not preferred (the C2's viewfinder
    // would run at 1920x1080 on a 720 px wide screen).
    void viewfinder()
    {
        QCOMPARE(CameraSizes::viewfinderWide(sizes(c2View), 720), QSize(1280, 720));
        // the jp26's screen is 1032 wide: no 1835x1032, the largest 16:9
        // (stock picks the same)
        QCOMPARE(CameraSizes::viewfinderWide(sizes(jpView), 1032), QSize(2560, 1440));
        QCOMPARE(CameraSizes::viewfinderWide(sizes(jpView), 1080), QSize(1920, 1080));
        // the screen's size not offered: the largest 16:9
        QCOMPARE(CameraSizes::viewfinderWide(sizes(c2View), 1000), QSize(1920, 1080));
    }
};

QTEST_APPLESS_MAIN(TestCameraSizes)
#include "tst_camerasizes.moc"
