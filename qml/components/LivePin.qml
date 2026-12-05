// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick 2.6
import Sailfish.Silica 1.0

// Live location's pin (the author's ask, 12-05): the theme's
// icon-m-location filled, which the theme does not have. The shipped SVG
// is white (live-pin.svg); a shader paints its shape in `color`, so it
// follows the ambience as the theme's own icons do.
Item {
    id: pin

    property color color: Theme.highlightColor
    property real size: Theme.iconSizeMedium

    width: size
    height: size

    Image {
        id: shape
        anchors.fill: parent
        source: "live-pin.svg"
        sourceSize.width: pin.size
        sourceSize.height: pin.size
        visible: false
    }
    ShaderEffect {
        anchors.fill: parent
        property variant source: shape
        property color tint: pin.color
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source;
            uniform lowp vec4 tint;
            uniform lowp float qt_Opacity;
            void main() {
                lowp float a = texture2D(source, qt_TexCoord0).a * tint.a * qt_Opacity;
                gl_FragColor = vec4(tint.rgb * a, a);
            }"
    }
}
