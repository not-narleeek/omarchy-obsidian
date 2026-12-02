import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property real iconSize: Style.font.icon
  readonly property real aspectRatio: 0.86
  property real artworkScale: 0.96
  property color color: Commons.Color.foreground

  width: iconSize * aspectRatio
  height: iconSize
  implicitWidth: iconSize * aspectRatio
  implicitHeight: iconSize

  Shape {
    anchors.fill: parent
    antialiasing: true
    layer.enabled: true
    layer.samples: 4
    scale: root.artworkScale

    // Upper-left facet
    ShapePath {
      fillColor: Util.alpha(root.color, 0.56)
      strokeColor: fillColor
      strokeWidth: 0.35
      startX: root.width * 0.20; startY: root.height * 0.24
      PathLine { x: root.width * 0.58; y: root.height * 0.02 }
      PathLine { x: root.width * 0.44; y: root.height * 0.34 }
      PathLine { x: root.width * 0.20; y: root.height * 0.24 }
    }

    // Main top-right facet (brightest)
    ShapePath {
      fillColor: Util.alpha(root.color, 0.96)
      strokeColor: fillColor
      strokeWidth: 0.35
      startX: root.width * 0.58; startY: root.height * 0.02
      PathLine { x: root.width * 0.86; y: root.height * 0.28 }
      PathLine { x: root.width * 0.58; y: root.height * 0.68 }
      PathLine { x: root.width * 0.44; y: root.height * 0.34 }
      PathLine { x: root.width * 0.58; y: root.height * 0.02 }
    }

    // Far-right facet
    ShapePath {
      fillColor: Util.alpha(root.color, 0.74)
      strokeColor: fillColor
      strokeWidth: 0.35
      startX: root.width * 0.86; startY: root.height * 0.28
      PathLine { x: root.width * 0.94; y: root.height * 0.72 }
      PathLine { x: root.width * 0.58; y: root.height * 0.68 }
      PathLine { x: root.width * 0.86; y: root.height * 0.28 }
    }

    // Lower-left shadow facet
    ShapePath {
      fillColor: Util.alpha(root.color, 0.40)
      strokeColor: fillColor
      strokeWidth: 0.35
      startX: root.width * 0.20; startY: root.height * 0.24
      PathLine { x: root.width * 0.44; y: root.height * 0.34 }
      PathLine { x: root.width * 0.58; y: root.height * 0.68 }
      PathLine { x: root.width * 0.04; y: root.height * 0.66 }
      PathLine { x: root.width * 0.20; y: root.height * 0.24 }
    }

    // Bottom-left facet
    ShapePath {
      fillColor: Util.alpha(root.color, 0.66)
      strokeColor: fillColor
      strokeWidth: 0.35
      startX: root.width * 0.04; startY: root.height * 0.66
      PathLine { x: root.width * 0.58; y: root.height * 0.68 }
      PathLine { x: root.width * 0.48; y: root.height * 0.98 }
      PathLine { x: root.width * 0.04; y: root.height * 0.66 }
    }

    // Bottom-right facet
    ShapePath {
      fillColor: Util.alpha(root.color, 0.86)
      strokeColor: fillColor
      strokeWidth: 0.35
      startX: root.width * 0.58; startY: root.height * 0.68
      PathLine { x: root.width * 0.94; y: root.height * 0.72 }
      PathLine { x: root.width * 0.48; y: root.height * 0.98 }
      PathLine { x: root.width * 0.58; y: root.height * 0.68 }
    }
  }
}
