// SPDX-FileCopyrightText: 2026 Thorch contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick

Canvas {
    id: root

    property string name: "perf"
    property color iconColor: "#f3f6fc"

    implicitWidth: 20
    implicitHeight: 20
    renderStrategy: Canvas.Cooperative
    onNameChanged: requestPaint()
    onIconColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d");
        const w = width;
        const h = height;
        ctx.reset();
        ctx.clearRect(0, 0, w, h);
        ctx.strokeStyle = root.iconColor;
        ctx.fillStyle = root.iconColor;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";
        const s = Math.min(w, h) / 24;
        ctx.scale(s, s);
        ctx.lineWidth = 2;
        switch (root.name) {
        case "wifi":
            ctx.beginPath();
            ctx.arc(12, 18.5, 1.5, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.arc(12, 18, 5.2, Math.PI * 1.25, Math.PI * 1.75);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 18, 9.2, Math.PI * 1.25, Math.PI * 1.75);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 18, 13.2, Math.PI * 1.28, Math.PI * 1.72);
            ctx.stroke();
            break;
        case "wifi-off":
            ctx.beginPath();
            ctx.arc(12, 18.5, 1.5, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.arc(12, 18, 5.2, Math.PI * 1.25, Math.PI * 1.75);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 18, 9.2, Math.PI * 1.25, Math.PI * 1.75);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(4.5, 4.5);
            ctx.lineTo(19.5, 19.5);
            ctx.stroke();
            break;
        case "bluetooth":
            ctx.beginPath();
            ctx.moveTo(7, 7);
            ctx.lineTo(17, 16.5);
            ctx.lineTo(12, 21);
            ctx.lineTo(12, 3);
            ctx.lineTo(17, 7.5);
            ctx.lineTo(7, 17);
            ctx.stroke();
            break;
        case "mouse":
            ctx.beginPath();
            ctx.moveTo(6, 3);
            ctx.lineTo(6, 19);
            ctx.lineTo(10.5, 14.8);
            ctx.lineTo(14.5, 20.5);
            ctx.lineTo(17, 19.2);
            ctx.lineTo(13, 13.5);
            ctx.lineTo(18.5, 13.2);
            ctx.closePath();
            ctx.stroke();
            break;
        case "keyboard":
            ctx.beginPath();
            ctx.roundedRect(2.5, 6, 19, 12, 2.5, 2.5);
            ctx.stroke();
            for (let x = 5.5; x <= 18.5; x += 3.25) {
                ctx.fillRect(x - 0.9, 9.2, 1.8, 1.8);
                ctx.fillRect(x - 0.9, 12.2, 1.8, 1.8);
            }
            ctx.fillRect(7.5, 15.1, 9, 1.5);
            break;
        case "rgb":
            ctx.beginPath();
            ctx.arc(12, 12, 4.2, 0, Math.PI * 2);
            ctx.stroke();
            for (let i = 0; i < 6; i++) {
                const a = (i * Math.PI) / 3;
                ctx.beginPath();
                ctx.moveTo(12 + Math.cos(a) * 6.8, 12 + Math.sin(a) * 6.8);
                ctx.lineTo(12 + Math.cos(a) * 9.5, 12 + Math.sin(a) * 9.5);
                ctx.stroke();
            }
            break;
        case "lavd":
        case "perf":
            ctx.beginPath();
            ctx.arc(12, 13.5, 8.2, Math.PI * 0.85, Math.PI * 2.15);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(12, 13.5);
            ctx.lineTo(16.8, 8.7);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 13.5, 1.6, 0, Math.PI * 2);
            ctx.fill();
            break;
        case "fan":
            ctx.beginPath();
            ctx.arc(12, 12, 2.2, 0, Math.PI * 2);
            ctx.fill();
            for (let b = 0; b < 3; b++) {
                const a = (b * Math.PI * 2) / 3 - Math.PI / 2;
                ctx.save();
                ctx.translate(12 + Math.cos(a) * 5.8, 12 + Math.sin(a) * 5.8);
                ctx.rotate(a + 0.5);
                ctx.scale(1, 0.55);
                ctx.beginPath();
                ctx.arc(0, 0, 3.8, 0, Math.PI * 2);
                ctx.stroke();
                ctx.restore();
            }
            break;
        case "temp":
            ctx.beginPath();
            ctx.arc(12, 16.8, 3.3, Math.PI * 0.72, Math.PI * 2.28);
            ctx.lineTo(14, 5.2);
            ctx.arc(12, 5.2, 2, 0, Math.PI, true);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 16.8, 1.5, 0, Math.PI * 2);
            ctx.fill();
            ctx.beginPath();
            ctx.moveTo(12, 16.8);
            ctx.lineTo(12, 9.5);
            ctx.stroke();
            break;
        case "swap":
            ctx.beginPath();
            ctx.moveTo(7, 10);
            ctx.lineTo(7, 4.5);
            ctx.lineTo(4, 7.5);
            ctx.moveTo(7, 4.5);
            ctx.lineTo(10, 7.5);
            ctx.moveTo(17, 14);
            ctx.lineTo(17, 19.5);
            ctx.lineTo(14, 16.5);
            ctx.moveTo(17, 19.5);
            ctx.lineTo(20, 16.5);
            ctx.stroke();
            break;
        case "move-top":
            ctx.beginPath();
            ctx.roundedRect(4, 3.5, 16, 7.5, 1.8, 1.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(12, 20.5);
            ctx.lineTo(12, 13.5);
            ctx.lineTo(8.5, 16.8);
            ctx.moveTo(12, 13.5);
            ctx.lineTo(15.5, 16.8);
            ctx.stroke();
            break;
        case "move-bot":
            ctx.beginPath();
            ctx.roundedRect(4, 13, 16, 7.5, 1.8, 1.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(12, 3.5);
            ctx.lineTo(12, 10.5);
            ctx.lineTo(8.5, 7.2);
            ctx.moveTo(12, 10.5);
            ctx.lineTo(15.5, 7.2);
            ctx.stroke();
            break;
        case "snap-left":
            ctx.beginPath();
            ctx.roundedRect(3.5, 4.5, 17, 15, 2, 2);
            ctx.stroke();
            ctx.fillRect(4.5, 5.5, 7.5, 13);
            break;
        case "snap-right":
            ctx.beginPath();
            ctx.roundedRect(3.5, 4.5, 17, 15, 2, 2);
            ctx.stroke();
            ctx.fillRect(12, 5.5, 7.5, 13);
            break;
        case "maximize":
            ctx.beginPath();
            ctx.roundedRect(4, 4.5, 16, 15, 2.2, 2.2);
            ctx.stroke();
            ctx.fillRect(4, 4.5, 16, 4.2);
            break;
        case "close":
            ctx.beginPath();
            ctx.moveTo(6.5, 6.5);
            ctx.lineTo(17.5, 17.5);
            ctx.moveTo(17.5, 6.5);
            ctx.lineTo(6.5, 17.5);
            ctx.stroke();
            break;
        case "volume":
            ctx.beginPath();
            ctx.moveTo(4, 9.5);
            ctx.lineTo(8, 9.5);
            ctx.lineTo(13, 5.2);
            ctx.lineTo(13, 18.8);
            ctx.lineTo(8, 14.5);
            ctx.lineTo(4, 14.5);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(14.5, 12, 3.5, -Math.PI * 0.35, Math.PI * 0.35);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(14.5, 12, 6.4, -Math.PI * 0.35, Math.PI * 0.35);
            ctx.stroke();
            break;
        case "mute":
            ctx.beginPath();
            ctx.moveTo(4, 9.5);
            ctx.lineTo(8, 9.5);
            ctx.lineTo(13, 5.2);
            ctx.lineTo(13, 18.8);
            ctx.lineTo(8, 14.5);
            ctx.lineTo(4, 14.5);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(16, 9);
            ctx.lineTo(20.5, 15);
            ctx.moveTo(20.5, 9);
            ctx.lineTo(16, 15);
            ctx.stroke();
            break;
        case "sun":
            ctx.beginPath();
            ctx.arc(12, 12, 4, 0, Math.PI * 2);
            ctx.stroke();
            for (let i = 0; i < 8; i++) {
                const a = (i * Math.PI) / 4;
                ctx.beginPath();
                ctx.moveTo(12 + Math.cos(a) * 6.5, 12 + Math.sin(a) * 6.5);
                ctx.lineTo(12 + Math.cos(a) * 9, 12 + Math.sin(a) * 9);
                ctx.stroke();
            }
            break;
        case "apps":
            for (let row = 0; row < 3; row++) {
                for (let col = 0; col < 3; col++) {
                    ctx.beginPath();
                    ctx.roundedRect(4.5 + col * 5.6, 4.5 + row * 5.6, 3.6, 3.6, 1, 1);
                    ctx.fill();
                }
            }
            break;
        case "tasks":
            ctx.beginPath();
            ctx.moveTo(12, 4.2);
            ctx.lineTo(20, 8.5);
            ctx.lineTo(12, 12.8);
            ctx.lineTo(4, 8.5);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(4, 12.5);
            ctx.lineTo(12, 16.8);
            ctx.lineTo(20, 12.5);
            ctx.moveTo(4, 16.2);
            ctx.lineTo(12, 20.5);
            ctx.lineTo(20, 16.2);
            ctx.stroke();
            break;
        case "tools":
            ctx.beginPath();
            ctx.moveTo(14.5, 4.5);
            ctx.arc(15.5, 8.5, 4, -Math.PI * 0.4, Math.PI * 1.15);
            ctx.lineTo(6.5, 19.5);
            ctx.lineTo(4.5, 17.5);
            ctx.lineTo(12.2, 9.8);
            ctx.closePath();
            ctx.stroke();
            break;
        case "settings":
            ctx.beginPath();
            ctx.arc(12, 12, 3.2, 0, Math.PI * 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 12, 6.8, 0, Math.PI * 2);
            ctx.stroke();
            for (let i = 0; i < 6; i++) {
                const a = (i * Math.PI) / 3;
                ctx.beginPath();
                ctx.moveTo(12 + Math.cos(a) * 6.8, 12 + Math.sin(a) * 6.8);
                ctx.lineTo(12 + Math.cos(a) * 9.5, 12 + Math.sin(a) * 9.5);
                ctx.stroke();
            }
            break;
        case "chevron-down":
            ctx.beginPath();
            ctx.moveTo(6, 9);
            ctx.lineTo(12, 15);
            ctx.lineTo(18, 9);
            ctx.stroke();
            break;
        case "sleep":
            ctx.beginPath();
            ctx.arc(13.2, 12, 7.2, Math.PI * 0.35, Math.PI * 1.75);
            ctx.arc(16, 9.8, 5.6, Math.PI * 1.55, Math.PI * 0.55, true);
            ctx.closePath();
            ctx.stroke();
            break;
        case "deck":
            ctx.beginPath();
            ctx.roundedRect(3, 6.5, 18, 11, 3, 3);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(7.5, 10);
            ctx.lineTo(7.5, 14);
            ctx.moveTo(5.5, 12);
            ctx.lineTo(9.5, 12);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(15.5, 10.6, 1.1, 0, Math.PI * 2);
            ctx.arc(17.7, 13, 1.1, 0, Math.PI * 2);
            ctx.fill();
            break;
        case "vitals":
            ctx.beginPath();
            ctx.moveTo(3, 12.5);
            ctx.lineTo(7.5, 12.5);
            ctx.lineTo(10, 6);
            ctx.lineTo(13.8, 18);
            ctx.lineTo(16.5, 11);
            ctx.lineTo(21, 11);
            ctx.stroke();
            break;
        case "theme":
            ctx.beginPath();
            ctx.arc(12, 12, 8, 0, Math.PI * 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 12, 8, -Math.PI / 2, Math.PI / 2);
            ctx.closePath();
            ctx.fill();
            break;
        case "power":
            ctx.beginPath();
            ctx.arc(12, 13, 6.8, -Math.PI * 0.28, Math.PI * 1.28);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(12, 4.5);
            ctx.lineTo(12, 12);
            ctx.stroke();
            break;
        case "reboot":
            ctx.beginPath();
            ctx.arc(12, 12, 6.8, Math.PI * 0.2, Math.PI * 1.82);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(16.5, 5.2);
            ctx.lineTo(19.2, 8.2);
            ctx.lineTo(15.2, 9.2);
            ctx.stroke();
            break;
        case "search":
            ctx.beginPath();
            ctx.arc(10.5, 10.5, 5.8, 0, Math.PI * 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(15, 15);
            ctx.lineTo(19.5, 19.5);
            ctx.stroke();
            break;
        case "caffeine":
            // Coffee cup + steam lines
            ctx.beginPath();
            ctx.roundedRect(4.5, 10, 11.5, 8.5, 2.2, 2.2);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(16.2, 13.8, 2.6, -Math.PI * 0.5, Math.PI * 0.5);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(8, 6.8);
            ctx.lineTo(8, 4.4);
            ctx.moveTo(12, 6.8);
            ctx.lineTo(12, 4.4);
            ctx.stroke();
            break;
        case "hz":
            // Refresh cycle / wave icon
            ctx.beginPath();
            ctx.arc(12, 12, 7.6, Math.PI * 0.15, Math.PI * 1.68);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(16.6, 5.2);
            ctx.lineTo(19.4, 8);
            ctx.lineTo(15.5, 9);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(8.5, 13.5);
            ctx.lineTo(11, 9.5);
            ctx.lineTo(13, 14.5);
            ctx.lineTo(15.5, 10.5);
            ctx.stroke();
            break;
        case "kb-screen":
            // Dual-screen swap icon
            ctx.beginPath();
            ctx.roundedRect(4, 3.8, 16, 6.6, 1.8, 1.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.roundedRect(4, 13.6, 16, 6.6, 1.8, 1.8);
            ctx.stroke();
            ctx.fillRect(7.5, 16, 9, 1.8);
            break;
        case "mic":
            ctx.beginPath();
            ctx.roundedRect(9, 4, 6, 10, 3, 3);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 12, 6.2, 0, Math.PI);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(12, 18.2);
            ctx.lineTo(12, 21);
            ctx.moveTo(8.8, 21);
            ctx.lineTo(15.2, 21);
            ctx.stroke();
            break;
        case "mic-off":
            ctx.beginPath();
            ctx.roundedRect(9, 4, 6, 10, 3, 3);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 12, 6.2, 0, Math.PI);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(12, 18.2);
            ctx.lineTo(12, 21);
            ctx.moveTo(4.5, 4.5);
            ctx.lineTo(19.5, 19.5);
            ctx.stroke();
            break;
        case "nightlight":
            // Warm half-moon with soft glow rays
            ctx.beginPath();
            ctx.arc(11.5, 12.2, 6.8, Math.PI * 0.3, Math.PI * 1.72);
            ctx.arc(14.5, 10, 5.2, Math.PI * 1.55, Math.PI * 0.55, true);
            ctx.closePath();
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(17.5, 6.5, 1.2, 0, Math.PI * 2);
            ctx.fill();
            break;
        case "airplane":
            ctx.beginPath();
            ctx.moveTo(12, 3.5);
            ctx.lineTo(12, 20.5);
            ctx.moveTo(4.2, 11.2);
            ctx.lineTo(12, 8.6);
            ctx.lineTo(19.8, 11.2);
            ctx.moveTo(8.5, 19.5);
            ctx.lineTo(12, 17.5);
            ctx.lineTo(15.5, 19.5);
            ctx.stroke();
            break;
        case "camera":
            ctx.beginPath();
            ctx.roundedRect(3.5, 7, 17, 12, 2.5, 2.5);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(8, 7);
            ctx.lineTo(9.5, 4.8);
            ctx.lineTo(14.5, 4.8);
            ctx.lineTo(16, 7);
            ctx.stroke();
            ctx.beginPath();
            ctx.arc(12, 13, 3.2, 0, Math.PI * 2);
            ctx.stroke();
            break;
        case "haptics":
            // Center phone/device body with vibration waves on both sides
            ctx.beginPath();
            ctx.roundedRect(8.2, 4.5, 7.6, 15, 1.8, 1.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(5.4, 8.2);
            ctx.lineTo(4.2, 10.1);
            ctx.lineTo(5.4, 12);
            ctx.lineTo(4.2, 13.9);
            ctx.lineTo(5.4, 15.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(18.6, 8.2);
            ctx.lineTo(19.8, 10.1);
            ctx.lineTo(18.6, 12);
            ctx.lineTo(19.8, 13.9);
            ctx.lineTo(18.6, 15.8);
            ctx.stroke();
            break;
        case "laptop":
            // Clamshell laptop/trackpad+keyboard glyph
            ctx.beginPath();
            ctx.roundedRect(4, 4.2, 16, 10.5, 2, 2);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(2.5, 17.5);
            ctx.lineTo(21.5, 17.5);
            ctx.stroke();
            ctx.fillRect(9.5, 15.2, 5, 1.6);
            break;
        case "swap-vertical":
            ctx.beginPath();
            ctx.moveTo(8, 19);
            ctx.lineTo(8, 5);
            ctx.lineTo(5, 8);
            ctx.moveTo(8, 5);
            ctx.lineTo(11, 8);
            ctx.moveTo(16, 5);
            ctx.lineTo(16, 19);
            ctx.lineTo(13, 16);
            ctx.moveTo(16, 19);
            ctx.lineTo(19, 16);
            ctx.stroke();
            break;
        case "trackpad":
            // Precision glass trackpad with lower left/right click bar
            ctx.beginPath();
            ctx.roundedRect(3, 4.5, 18, 15, 2.8, 2.8);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(3, 15.2);
            ctx.lineTo(21, 15.2);
            ctx.moveTo(12, 15.2);
            ctx.lineTo(12, 19.5);
            ctx.stroke();
            break;
        case "battery":
            ctx.beginPath();
            ctx.roundedRect(2.5, 7, 17, 10, 2, 2);
            ctx.stroke();
            ctx.fillRect(20, 10, 1.8, 4);
            ctx.fillRect(5, 9.4, 10, 5.2);
            break;
        case "memory":
            ctx.beginPath();
            ctx.roundedRect(5.5, 5.5, 13, 13, 2, 2);
            ctx.stroke();
            ctx.fillRect(9, 9, 6, 6);
            for (let p = 8; p <= 16; p += 4) {
                ctx.beginPath();
                ctx.moveTo(p, 2.5);
                ctx.lineTo(p, 5.5);
                ctx.moveTo(p, 18.5);
                ctx.lineTo(p, 21.5);
                ctx.moveTo(2.5, p);
                ctx.lineTo(5.5, p);
                ctx.moveTo(18.5, p);
                ctx.lineTo(21.5, p);
                ctx.stroke();
            }
            break;
        }
    }
}
