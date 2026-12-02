// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick 2.6
import Sailfish.Silica 1.0

// Built into the binary (src/outdated.qrc), so it belongs to the running
// process: shown in place of any page that would come from an update
// installed under it (InstallCheck.h). The text is in the running
// process's texts as well (harbour-rustrx.qml has its //% line).
Page {
    // showVoip looks for it: one is enough
    objectName: "outdatedPage"
    SilicaFlickable {
        anchors.fill: parent

        ViewPlaceholder {
            enabled: true
            text: qsTrId("rustrx-no-app-updated")
        }
    }
}
