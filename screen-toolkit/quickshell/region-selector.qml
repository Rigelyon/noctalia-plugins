import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: shell

    PanelWindow {
        id: win

        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "screen-toolkit-region-selector"

        // ── Selection State ──────────────────────────────────
        property real selX: 0
        property real selY: 0
        property real selW: 0
        property real selH: 0
        property real mouseXPos: 0
        property real mouseYPos: 0
        property point startPos
        property bool dragging: false
        property bool selectionFinished: false
        property string freezeImage: Quickshell.env("FREEZE_IMAGE") || ""
        property string outFile: Quickshell.env("REGION_OUT_FILE") || ""
        property real customDimOpacity: {
            var v = parseFloat(Quickshell.env("REGION_DIM_OPACITY"))
            return (!isNaN(v) && v >= 0.0 && v <= 1.0) ? v : 0.72
        }
        property real fadeOpacity: freezeImage !== "" ? 1.0 : 0.0

        function cancelSelection() {
            win.selectionFinished = true
            win.visible = false
            Qt.exit(1)
        }

        Component.onCompleted: {
            if (win.freezeImage === "") {
                fadeOpacity = 0.0
                fadeIn.restart()
            } else {
                fadeOpacity = 1.0
            }
        }

        NumberAnimation {
            id: fadeIn; target: win; property: "fadeOpacity"
            from: 0.0; to: 1.0; duration: 90; easing.type: Easing.OutCubic
        }

        // ── Frozen Screen Background (when freeze mode is active) ──
        Image {
            anchors.fill: parent
            visible: win.freezeImage !== "" && !win.selectionFinished
            source: win.freezeImage !== "" ? ("file://" + win.freezeImage) : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            cache: false
            z: 0
        }

        // ── GLSL Shader Dimming ──────────────────────────────
        ShaderEffect {
            anchors.fill: parent; z: 1
            visible: !win.selectionFinished
            opacity: win.fadeOpacity
            property vector4d selectionRect: Qt.vector4d(win.selX, win.selY, win.selW, win.selH)
            property real dimOpacity: win.customDimOpacity
            property vector2d screenSize: Qt.vector2d(win.width, win.height)
            property real borderRadius: 0.0
            property real outlineThickness: 0.0
            fragmentShader: Qt.resolvedUrl("dimming.frag.qsb")
        }

        // ── Crosshair (pre-drag) — Rectangle-based ──────────
        // Shadow lines
        Rectangle {
            visible: !win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 2
            x: win.mouseXPos - 1.25; y: 0; width: 2.5; height: win.height
            color: Qt.rgba(0,0,0,0.45)
        }
        Rectangle {
            visible: !win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 2
            x: 0; y: win.mouseYPos - 1.25; width: win.width; height: 2.5
            color: Qt.rgba(0,0,0,0.45)
        }
        // White lines
        Rectangle {
            visible: !win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 3
            x: win.mouseXPos - 0.5; y: 0; width: 1; height: win.height
            color: Qt.rgba(1,1,1,0.92)
        }
        Rectangle {
            visible: !win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 3
            x: 0; y: win.mouseYPos - 0.5; width: win.width; height: 1
            color: Qt.rgba(1,1,1,0.92)
        }

        // ── Edge Guides (during drag) — Rectangle-based ─────
        // Shadow lines (4 edges)
        Rectangle {
            visible: win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 2
            x: win.selX - 1.25; y: 0; width: 2.5; height: win.height
            color: Qt.rgba(0,0,0,0.45)
        }
        Rectangle {
            visible: win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 2
            x: win.selX + win.selW - 1.25; y: 0; width: 2.5; height: win.height
            color: Qt.rgba(0,0,0,0.45)
        }
        Rectangle {
            visible: win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 2
            x: 0; y: win.selY - 1.25; width: win.width; height: 2.5
            color: Qt.rgba(0,0,0,0.45)
        }
        Rectangle {
            visible: win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 2
            x: 0; y: win.selY + win.selH - 1.25; width: win.width; height: 2.5
            color: Qt.rgba(0,0,0,0.45)
        }
        // White lines (4 edges)
        Rectangle {
            visible: win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 3
            x: win.selX - 0.5; y: 0; width: 1; height: win.height
            color: Qt.rgba(1,1,1,0.92)
        }
        Rectangle {
            visible: win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 3
            x: win.selX + win.selW - 0.5; y: 0; width: 1; height: win.height
            color: Qt.rgba(1,1,1,0.92)
        }
        Rectangle {
            visible: win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 3
            x: 0; y: win.selY - 0.5; width: win.width; height: 1
            color: Qt.rgba(1,1,1,0.92)
        }
        Rectangle {
            visible: win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 3
            x: 0; y: win.selY + win.selH - 0.5; width: win.width; height: 1
            color: Qt.rgba(1,1,1,0.92)
        }

        // ── Corner + Mid-edge Handles ────────────────────────
        Repeater {
            model: (win.dragging && !win.selectionFinished && win.selW > 30 && win.selH > 30) ? 8 : 0
            delegate: Rectangle {
                z: 11; width: 7; height: 7; radius: 1; color: "white"
                border.color: Qt.rgba(0,0,0,0.55); border.width: 1
                opacity: win.fadeOpacity
                readonly property real hx: win.selX; readonly property real hy: win.selY
                readonly property real hw: win.selW; readonly property real hh: win.selH
                readonly property real mx: hx + hw / 2; readonly property real my: hy + hh / 2
                x: [hx, mx, hx+hw, hx+hw, hx+hw, mx, hx, hx][index] - 3.5
                y: [hy, hy, hy, my, hy+hh, hy+hh, hy+hh, my][index] - 3.5
            }
        }

        property string selectorMode: Quickshell.env("SELECTOR_MODE") || ""

        // ── Size Badge ───────────────────────────────────────
        Rectangle {
            visible: win.dragging && !win.selectionFinished && win.selW > 20
            opacity: win.fadeOpacity
            x: Math.max(4, Math.min(win.selX + win.selW / 2 - width / 2, win.width - width - 4))
            y: win.selY > height + 8 ? win.selY - height - 8 : win.selY + win.selH + 8
            width: selSizeLabel.implicitWidth + 16; height: selSizeLabel.implicitHeight + 10; radius: 6
            color: Qt.rgba(0, 0, 0, 0.75); z: 10
            Text {
                id: selSizeLabel; anchors.centerIn: parent
                text: (win.selectorMode ? win.selectorMode + "\n" : "") + Math.round(win.selW) + " × " + Math.round(win.selH)
                color: "white"; font.pixelSize: 12; font.family: "monospace"; font.weight: Font.Bold
                horizontalAlignment: Text.AlignHCenter
            }
        }

        // ── Cursor Coordinates & Mode ────────────────────────
        Rectangle {
            visible: !win.dragging && !win.selectionFinished; opacity: win.fadeOpacity; z: 10
            width: coordLabel.implicitWidth + 16; height: coordLabel.implicitHeight + 10; radius: 5
            color: Qt.rgba(0, 0, 0, 0.72)
            x: { var bx = win.mouseXPos + 18; return bx + width > win.width - 4 ? win.mouseXPos - width - 18 : bx }
            y: { var by = win.mouseYPos + 18; return by + height > win.height - 4 ? win.mouseYPos - height - 18 : by }
            Text {
                id: coordLabel; anchors.centerIn: parent
                text: (win.selectorMode ? win.selectorMode + "\n" : "") + Math.round(win.mouseXPos) + ", " + Math.round(win.mouseYPos)
                color: Qt.rgba(1,1,1,0.85); font.pixelSize: 11; font.family: "monospace"
                horizontalAlignment: Text.AlignHCenter
            }
        }

        // ── Mouse Interaction ────────────────────────────────
        MouseArea {
            anchors.fill: parent; hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.CrossCursor; z: 4

            onPressed: (mouse) => {
                if (mouse.button === Qt.RightButton) { win.cancelSelection(); return }
                win.startPos = Qt.point(mouse.x, mouse.y)
                win.selX = mouse.x; win.selY = mouse.y
                win.selW = 0; win.selH = 0
                win.dragging = true
            }

            onPositionChanged: (mouse) => {
                win.mouseXPos = mouse.x; win.mouseYPos = mouse.y
                if (win.dragging) {
                    win.selX = Math.min(win.startPos.x, mouse.x)
                    win.selY = Math.min(win.startPos.y, mouse.y)
                    win.selW = Math.abs(mouse.x - win.startPos.x)
                    win.selH = Math.abs(mouse.y - win.startPos.y)
                }
            }

            onReleased: (mouse) => {
                if (mouse.button === Qt.RightButton) return
                var w = Math.round(win.selW), h = Math.round(win.selH)
                if (w > 4 && h > 4) {
                    win.selectionFinished = true
                    win.visible = false
                    var gx = Math.round(win.selX)
                    var gy = Math.round(win.selY)
                    var geom = gx + "," + gy + " " + w + "x" + h
                    if (win.outFile !== "") {
                        regionWriteProc.exec({ command: [
                            "sh", "-c",
                            "printf '%s\\n' \"$1\" > \"$2\"",
                            "--", geom, win.outFile
                        ]})
                    } else {
                        console.info(geom)
                        Qt.exit(0)
                    }
                } else {
                    win.cancelSelection()
                }
            }
        }

        Shortcut {
            sequence: "Escape"; enabled: win.visible
            onActivated: win.cancelSelection()
        }
    }

    Process {
        id: regionWriteProc
        onExited: (exitCode, exitStatus) => Qt.exit(exitCode === 0 ? 0 : 1)
    }
}
