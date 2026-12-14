import QtQuick

// Neon Noir: neon tubes, what it holds lit round (shaders/neon_glow.frag, one pass over a
// static layer: drawn again only when it changes): each tube in its own colour, or all in
// `glow` when set. On a padded item with room for the glow. In place of dhrruvsharma's
// MultiEffect shadows, one per tube, which cost about 2 MB each here.
Item {
    id: tube

    property color glow: "transparent"
    property real strength: 1
    property real gain: 2.5
    property real pad: 16
    default property alias content: inner.data

    layer.enabled: true
    layer.effect: ShaderEffect {
        property var source
        property color color: Qt.rgba(tube.glow.r, tube.glow.g, tube.glow.b, tube.strength)
        property real tint: tube.glow.a > 0 ? 1 : 0
        property real radius: tube.pad
        property real gain: tube.gain
        readonly property vector2d texel: Qt.vector2d(1 / Math.max(1, width), 1 / Math.max(1, height))

        fragmentShader: Qt.resolvedUrl("shaders/neon_glow.frag.qsb")
    }

    Item {
        id: inner
        x: tube.pad
        y: tube.pad
        width: tube.width - 2 * tube.pad
        height: tube.height - 2 * tube.pad
    }
}
