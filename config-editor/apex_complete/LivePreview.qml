import QtQuick 2.15

/*
 * LivePreview: the instruments in Setting Details.
 *
 * A setting gets one of two things: a real in-game capture (previews/, shown by the panel,
 * not here), or nothing. This file is the exception for settings that are a number, a
 * shape or a path through the hardware, where the value itself is the picture: the FOV
 * cone, the resolution at scale, the frame queue. Nothing here imitates the game.
 *
 * Flat dark ground, blue the only accent and only on the thing the setting controls,
 * labels in small spaced capitals. Motion only where the setting is about time, as a
 * slow loop that meets itself at the ends.
 */
Item {
    id: root
    property string settingKey: ""
    property string value: ""

    // The setting is a number, a shape or a path through the hardware
    readonly property var instrumentKeys: [
        "cl_fov", "dvs_target_fps", "dvs_enable", "gamma", "sound_volume",
        "resolution", "defaultres", "defaultresheight", "display_mode",
        "mat_backbuffer_count", "mat_vsync_mode",
        "reticle_color", "fps_cap", "stretched", "reflex", "reflex_boost",
        "cl_gib_allow", "cl_ragdoll_maxcount"
    ]
    function supports(key) { return instrumentKeys.indexOf(key) >= 0 }

    property int resWidth: 1920
    property int resHeight: 1080
    property int nativeWidth: 1920
    property int nativeHeight: 1080
    property string aspectName: ""
    // Animated so switching ratio glides instead of jumping
    property real shapeRatio: 1.7778
    Behavior on shapeRatio { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    property real cornerRadius: 10
    // Rendered height as a share of the display's, eased: what the grid's cell size follows
    property real renderFrac: nativeHeight > 0 ? Math.max(0.2, Math.min(1, resHeight / nativeHeight)) : 1
    Behavior on renderFrac { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    onRenderFracChanged: canvas.requestPaint()

    // ---- numeric value, eased so a slider reads as movement rather than steps ----
    property real numValue: 0
    property real animValue: 0
    Behavior on animValue { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    // ---- which state is current, eased so the label marker slides between states ----
    property real statePos: 0
    property bool stateSlides: true
    Behavior on statePos { enabled: root.stateSlides; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    function stateIndex(key, v) {
        switch (key) {
        case "reflex": case "reflex_boost": case "stretched":
            return v === "1" ? 1 : 0;
        case "mat_backbuffer_count": return v === "2" ? 1 : 0;
        case "display_mode":         return v === "Fullscreen" ? 0 : (v.indexOf("Borderless") === 0 ? 1 : 2);
        }
        return 0;
    }

    // ---- time, for the settings that are about change over time. One slow loop, 0 to 1,
    //      and every drawing that uses it must meet itself at the ends. `freeze` holds it
    //      at one moment, for rendering a still. ----
    property real t: 0
    property real freeze: -1
    readonly property real now: freeze >= 0 ? freeze : t
    readonly property var loopKeys: ({ "mat_vsync_mode": 4000, "mat_backbuffer_count": 4000, "reflex": 4000,
                                       "reflex_boost": 4000, "dvs_enable": 9000, "cl_gib_allow": 4000 })
    NumberAnimation on t {
        from: 0; to: 1; loops: Animation.Infinite
        duration: root.loopKeys[root.settingKey] || 4000
        running: root.visible && root.freeze < 0 && root.loopKeys[root.settingKey] !== undefined
    }
    onTChanged: canvas.requestPaint()
    onFreezeChanged: canvas.requestPaint()

    function _syncNumeric() {
        var n = parseFloat(value);
        if (settingKey === "fps_cap" && n === 0) n = 300;      // uncapped = engine limit
        if (!isNaN(n)) { numValue = n; animValue = n; }
    }
    property string _shownKey: ""
    function _sync() {
        _syncNumeric();
        // Opening a different setting places the marker; only a change of value slides it
        var opened = _shownKey !== settingKey;
        _shownKey = settingKey;
        if (opened) { animValue = numValue; stateSlides = false; }
        statePos = stateIndex(settingKey, value);
        stateSlides = true;
        canvas.requestPaint();
    }
    onValueChanged: _sync()
    // No entrance of its own: the details panel fades the whole box when the setting changes
    onSettingKeyChanged: _sync()
    onAnimValueChanged: canvas.requestPaint()
    onStatePosChanged: canvas.requestPaint()
    onResWidthChanged: canvas.requestPaint()
    onResHeightChanged: canvas.requestPaint()
    onShapeRatioChanged: canvas.requestPaint()
    onAspectNameChanged: canvas.requestPaint()

    readonly property string logoUrl: Qt.resolvedUrl("assets/logo_mark.png")

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true
        renderStrategy: Canvas.Threaded
        Component.onCompleted: loadImage(root.logoUrl)
        onImageLoaded: requestPaint()

        // ======================= tokens =======================
        readonly property var cBg:        [12, 15, 22]
        readonly property var cGround:    [31, 38, 51]
        readonly property var cTop:       [104, 114, 134]     // a solid: lit top
        readonly property var cFront:     [70, 79, 97]        //          face toward the light
        readonly property var cSide:      [47, 54, 69]        //          face away from it
        readonly property var cSubTop:    [184, 193, 210]     // the subject of a drawing, lighter
        readonly property var cSubFront:  [134, 145, 166]
        readonly property var cSubSide:   [96, 106, 126]
        readonly property var cShadow:    [5, 7, 11]
        readonly property var cBlue:      [61, 136, 196]
        readonly property var cBlueHi:    [116, 180, 232]
        readonly property var cRed:       [229, 72, 77]
        readonly property var cInk:       [232, 235, 241]     // current label, readouts
        readonly property var cMid:       [138, 146, 162]
        readonly property var cDim:       [86, 93, 109]       // other labels
        readonly property var cHair:      [255, 255, 255]

        onPaint: {
            var ctx = getContext("2d");
            var w = width, h = height;
            ctx.reset();
            ctx.clearRect(0, 0, w, h);
            rr(ctx, 0, 0, w, h, root.cornerRadius);
            ctx.clip();
            ctx.fillStyle = rgb(cBg); ctx.fillRect(0, 0, w, h);

            var v = root.value;
            switch (root.settingKey) {
            case "cl_fov":               drawFov(ctx, w, h); break;
            case "dvs_target_fps":       drawTargetFps(ctx, w, h); break;
            case "fps_cap":              drawFpsCap(ctx, w, h); break;
            case "dvs_enable":           drawDynamicRes(ctx, w, h, v === "1"); break;
            case "gamma":                drawGamma(ctx, w, h); break;
            case "sound_volume":         drawVolume(ctx, w, h); break;
            case "resolution": case "defaultres": case "defaultresheight":
                                         drawResolution(ctx, w, h); break;
            case "display_mode":         drawDisplayMode(ctx, w, h); break;
            case "stretched":            drawStretched(ctx, w, h); break;
            case "mat_vsync_mode":       drawVsync(ctx, w, h, v); break;
            case "mat_backbuffer_count": drawBackbuffer(ctx, w, h, v === "2"); break;
            case "reflex": case "reflex_boost":
                                         drawReflex(ctx, w, h, v === "1"); break;
            case "reticle_color":        drawReticle(ctx, w, h, v); break;
            case "cl_gib_allow":         drawGibs(ctx, w, h, v === "1"); break;
            case "cl_ragdoll_maxcount":  drawRagdolls(ctx, w, h); break;
            default: break;
            }
        }

        // ======================= helpers =======================
        function rgb(c, a) { return "rgba(" + Math.round(c[0]) + "," + Math.round(c[1]) + "," + Math.round(c[2]) + "," + (a === undefined ? 1 : a) + ")"; }
        function mix(a, b, t) { return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]; }
        function clamp01(x) { return Math.max(0, Math.min(1, x)); }
        function smooth(x) { x = clamp01(x); return x * x * (3 - 2 * x); }
        function easeOut(x) { x = clamp01(x); return 1 - Math.pow(1 - x, 3); }
        function seeded(seed) { var s = seed; return function () { s = (s * 9301 + 49297) % 233280; return s / 233280; }; }
        // How much state i is the current one, 0..1, while the marker slides
        function emph(i) { return clamp01(1 - Math.abs(root.statePos - i)); }

        function rr(ctx, x, y, w, h, r) {
            r = Math.min(r, w / 2, h / 2);
            ctx.beginPath();
            ctx.moveTo(x + r, y);
            ctx.lineTo(x + w - r, y); ctx.arcTo(x + w, y, x + w, y + r, r);
            ctx.lineTo(x + w, y + h - r); ctx.arcTo(x + w, y + h, x + w - r, y + h, r);
            ctx.lineTo(x + r, y + h); ctx.arcTo(x, y + h, x, y + h - r, r);
            ctx.lineTo(x, y + r); ctx.arcTo(x, y, x + r, y, r);
            ctx.closePath();
        }
        function poly(ctx, pts) {
            ctx.beginPath();
            for (var i = 0; i < pts.length; i++) i ? ctx.lineTo(pts[i][0], pts[i][1]) : ctx.moveTo(pts[i][0], pts[i][1]);
            ctx.closePath();
        }
        function line(ctx, x0, y0, x1, y1) { ctx.beginPath(); ctx.moveTo(x0, y0); ctx.lineTo(x1, y1); ctx.stroke(); }
        function text(ctx, str, x, y, size, color, align) {
            ctx.font = "bold " + size + "px 'Gilmer Bold', 'Segoe UI', sans-serif";
            ctx.fillStyle = color; ctx.textAlign = align || "center"; ctx.textBaseline = "middle";
            ctx.fillText(str, x, y);
        }
        // Small spaced capitals: the one label style. Canvas has no letter spacing, so the
        // string is set a character at a time. Returns the width it took.
        function caps(ctx, str, x, y, color, align, size, track) {
            size = size || 10; track = track === undefined ? 1.6 : track;
            ctx.font = "bold " + size + "px 'Gilmer Bold', 'Segoe UI', sans-serif";
            ctx.textBaseline = "middle"; ctx.textAlign = "left"; ctx.fillStyle = color;
            var widths = [], total = 0, i;
            for (i = 0; i < str.length; i++) { widths.push(ctx.measureText(str[i]).width); total += widths[i]; }
            total += track * (str.length - 1);
            var cx = align === "left" ? x : (align === "right" ? x - total : x - total / 2);
            for (i = 0; i < str.length; i++) { ctx.fillText(str[i], cx, y); cx += widths[i] + track; }
            return total;
        }
        // The row of state labels under a drawing. The current one is bright and carries a
        // short blue rule, which slides when the value changes.
        function stateLabels(ctx, labels, xs, y) {
            for (var i = 0; i < labels.length; i++)
                caps(ctx, labels[i], xs[i], y, rgb(mix(cDim, cInk, emph(i))), "center");
            var lo = Math.max(0, Math.min(labels.length - 1, Math.floor(root.statePos)));
            var hi = Math.min(labels.length - 1, lo + 1), f = clamp01(root.statePos - lo);
            var mx = xs[lo] + (xs[hi] - xs[lo]) * f;
            ctx.fillStyle = rgb(cBlue); rr(ctx, mx - 8, y + 10, 16, 2, 1); ctx.fill();
        }
        function hairline(ctx, x0, y0, x1, y1, a) {
            ctx.strokeStyle = rgb(cHair, a === undefined ? 0.07 : a); ctx.lineWidth = 1;
            line(ctx, Math.round(x0) + 0.5, y0, Math.round(x1) + 0.5, y1);
        }
        // The player marker shared by every drawing that has a viewpoint
        function viewer(ctx, x, y, angle, s) {
            s = s || 1;
            ctx.save(); ctx.translate(x, y); ctx.rotate(angle || 0); ctx.scale(s, s);
            ctx.fillStyle = rgb(cInk);
            ctx.beginPath(); ctx.moveTo(0, -10); ctx.lineTo(7, 7); ctx.lineTo(0, 3); ctx.lineTo(-7, 7); ctx.closePath(); ctx.fill();
            ctx.restore();
        }
        // A display: hairline bezel, dark glass, a quiet stand. Returns the glass rect.
        function display(ctx, x, y, w, h, stand) {
            rr(ctx, x, y, w, h, 7); ctx.fillStyle = rgb([8, 10, 15]); ctx.fill();
            ctx.strokeStyle = rgb([62, 71, 90]); ctx.lineWidth = 1.5; ctx.stroke();
            if (stand !== false) {
                ctx.fillStyle = rgb([44, 51, 66]);
                ctx.fillRect(x + w / 2 - 1, y + h + 1, 2, 8);
                rr(ctx, x + w / 2 - w * 0.11, y + h + 9, w * 0.22, 2, 1); ctx.fill();
            }
            return { x: x + 5, y: y + 5, w: w - 10, h: h - 10 };
        }
        // The grid that stands for rendered pixels, wherever a drawing shows a picture
        function pixelGrid(ctx, x, y, w, h, cell, a) {
            ctx.fillStyle = rgb(cBlue, 0.10); ctx.fillRect(x, y, w, h);
            ctx.strokeStyle = rgb(cBlueHi, a === undefined ? 0.22 : a); ctx.lineWidth = 1;
            var nx = Math.max(1, Math.round(w / cell)), ny = Math.max(1, Math.round(h / cell)), i;
            for (i = 1; i < nx; i++) line(ctx, Math.round(x + w * i / nx) + 0.5, y, Math.round(x + w * i / nx) + 0.5, y + h);
            for (i = 1; i < ny; i++) line(ctx, x, Math.round(y + h * i / ny) + 0.5, x + w, Math.round(y + h * i / ny) + 0.5);
        }

        // ======================= instruments =======================

        // --- Field of view: the cone. Past the in-game maximum it is drawn in red. ---
        function drawFov(ctx, w, h) {
            var fov = Math.max(70, Math.min(120, root.animValue || 90));
            var cx = w / 2, cy = h - 52, R = h * 0.66, s;
            var half = (fov / 2) * Math.PI / 180, halfMax = (110 / 2) * Math.PI / 180, up = -Math.PI / 2;
            ctx.strokeStyle = rgb(cHair, 0.05); ctx.lineWidth = 1;
            for (var r = 1; r <= 3; r++) { ctx.beginPath(); ctx.arc(cx, cy, R * r / 3, Math.PI, Math.PI * 2); ctx.stroke(); }

            var base = Math.min(half, halfMax);
            var g = ctx.createRadialGradient(cx, cy, 4, cx, cy, R);
            g.addColorStop(0, rgb(cBlue, 0.42)); g.addColorStop(1, rgb(cBlue, 0.05));
            ctx.beginPath(); ctx.moveTo(cx, cy); ctx.arc(cx, cy, R, up - base, up + base); ctx.closePath();
            ctx.fillStyle = g; ctx.fill();
            ctx.strokeStyle = rgb(cBlueHi, 0.9); ctx.lineWidth = 1.5; ctx.stroke();

            if (half > halfMax) {
                var gr = ctx.createRadialGradient(cx, cy, 4, cx, cy, R);
                gr.addColorStop(0, rgb(cRed, 0.42)); gr.addColorStop(1, rgb(cRed, 0.06));
                for (s = -1; s <= 1; s += 2) {
                    var a0 = s < 0 ? up - half : up + halfMax, a1 = s < 0 ? up - halfMax : up + half;
                    ctx.beginPath(); ctx.moveTo(cx, cy); ctx.arc(cx, cy, R, a0, a1); ctx.closePath();
                    ctx.fillStyle = gr; ctx.fill();
                    ctx.strokeStyle = rgb(cRed, 0.9); ctx.lineWidth = 1.5;
                    ctx.beginPath(); ctx.arc(cx, cy, R, a0, a1); ctx.stroke();
                    line(ctx, cx, cy, cx + s * Math.sin(half) * R, cy - Math.cos(half) * R);
                }
            }
            ctx.save(); ctx.setLineDash([3, 5]); ctx.strokeStyle = rgb(cHair, 0.20); ctx.lineWidth = 1;
            for (s = -1; s <= 1; s += 2) line(ctx, cx, cy, cx + s * Math.sin(halfMax) * (R + 12), cy - Math.cos(halfMax) * (R + 12));
            ctx.restore();
            for (s = -1; s <= 1; s += 2) caps(ctx, "110", cx + s * Math.sin(halfMax) * (R + 26), cy - Math.cos(halfMax) * (R + 26), rgb(cDim), "center", 10, 1);
            viewer(ctx, cx, cy - 1, 0, 1);
            text(ctx, Math.round(fov) + "°", cx, cy + 27, 15, rgb(fov > 110 ? cRed : cInk));
        }

        // --- The dial shared by Target FPS and FPS Cap ---
        function dial(ctx, w, h, frac, marks, fr, hit, live) {
            var cx = w / 2, cy = h * 0.58, R = h * 0.38, a0 = Math.PI * 0.8, a1 = Math.PI * 2.2;
            ctx.lineCap = "round";
            ctx.beginPath(); ctx.arc(cx, cy, R, a0, a1); ctx.strokeStyle = rgb([28, 34, 46]); ctx.lineWidth = 12; ctx.stroke();
            if (live) { ctx.beginPath(); ctx.arc(cx, cy, R, a0, a0 + (a1 - a0) * frac); ctx.strokeStyle = rgb(cBlue); ctx.lineWidth = 12; ctx.stroke(); }
            ctx.lineCap = "butt";
            for (var i = 0; i < marks.length; i++) {
                var a = a0 + (a1 - a0) * fr(marks[i]), on = live && marks[i] === hit;
                ctx.strokeStyle = rgb(on ? cInk : cDim, on ? 1 : 0.7); ctx.lineWidth = 1.5;
                line(ctx, cx + Math.cos(a) * (R + 13), cy + Math.sin(a) * (R + 13), cx + Math.cos(a) * (R + 19), cy + Math.sin(a) * (R + 19));
                caps(ctx, String(marks[i]), cx + Math.cos(a) * (R + 33), cy + Math.sin(a) * (R + 33), rgb(on ? cInk : cDim), "center", 10, 1);
            }
            if (live) {
                var na = a0 + (a1 - a0) * frac;
                ctx.strokeStyle = rgb(cInk); ctx.lineWidth = 2.5; ctx.lineCap = "round";
                line(ctx, cx + Math.cos(na) * (R - 24), cy + Math.sin(na) * (R - 24), cx + Math.cos(na) * (R - 6), cy + Math.sin(na) * (R - 6));
                ctx.lineCap = "butt";
            }
            return { cx: cx, cy: cy };
        }
        // Target FPS: the value is the target itself (30-100, the range Apex's menu offers),
        // or "default" / "custom" when the file holds something this editor does not name
        function drawTargetFps(ctx, w, h) {
            var named = !isNaN(parseFloat(root.value)), fps = named ? Math.round(root.animValue) : 0;
            function fr(f) { return clamp01((f - 30) / 70); }
            var d = dial(ctx, w, h, fr(fps), [30, 60, 75, 100], fr, fps, named);
            if (named) { text(ctx, fps, d.cx, d.cy - 8, 40, rgb(cInk)); caps(ctx, "FPS TARGET", d.cx, d.cy + 26, rgb(cDim)); }
            else {
                text(ctx, root.value === "default" ? "Default" : "Custom", d.cx, d.cy - 8, 27, rgb(cInk));
                caps(ctx, root.value === "default" ? "APEX'S OWN VALUE" : "NOT ONE OF THESE TARGETS", d.cx, d.cy + 26, rgb(cDim));
            }
        }
        // FPS cap: the value is frames per second; 0 means no cap, where the engine stops at 300
        function drawFpsCap(ctx, w, h) {
            var off = (parseInt(root.value) || 0) <= 0;
            var fps = Math.max(30, Math.min(300, Math.round(root.animValue || 300)));
            function fr(f) { return clamp01(Math.log(f / 30) / Math.log(10)); }
            var d = dial(ctx, w, h, fr(fps), [60, 120, 144, 165, 240, 300], fr, fps, !off);
            if (!off) { text(ctx, fps, d.cx, d.cy - 8, 40, rgb(cInk)); caps(ctx, (1000 / fps).toFixed(2) + " MS A FRAME", d.cx, d.cy + 26, rgb(cDim)); }
            else { text(ctx, "Off", d.cx, d.cy - 8, 40, rgb(cDim)); caps(ctx, "NO CAP · ENGINE LIMIT 300", d.cx, d.cy + 26, rgb(cDim)); }
        }

        // --- Dynamic resolution: load on the GPU rises and falls. On, the picture is drawn
        //     from fewer, larger pixels while the load is high and the framerate holds; off,
        //     the pixels stay and the framerate gives instead. The figures are examples. ---
        function drawDynamicRes(ctx, w, h, on) {
            // One loop, made of whole-number harmonics so it meets itself at the ends: a
            // slow rise and fall with smaller, faster movement riding on it, like real load.
            function wave(u) {
                var a = Math.PI * 2 * u;
                return clamp01(0.5 - 0.46 * Math.cos(a) + 0.13 * Math.sin(2 * a + 0.9) + 0.07 * Math.sin(5 * a + 2.1) + 0.035 * Math.sin(9 * a + 0.4));
            }
            var tt = root.now, swell = wave(tt);
            var load = 0.34 + 0.58 * swell;
            // the game answers the load a moment late
            var strain = clamp01((0.34 + 0.58 * wave(tt - 0.035) - 0.50) / 0.42);
            var scale = on ? 1 - 0.42 * strain : 1, fps = Math.round(on ? 144 - 2 * strain : 144 - 52 * strain);
            var dw = 330, dh = 186, dx = (w - dw) / 2, dy = 51, g = display(ctx, dx, dy, dw, dh);
            // pixels, growing from the middle so the change is a swell and not a jump
            var cell = 12 / scale, mx = g.x + g.w / 2, my = g.y + g.h / 2, q;
            ctx.save(); ctx.beginPath(); ctx.rect(g.x, g.y, g.w, g.h); ctx.clip();
            ctx.fillStyle = rgb(cBlue, 0.10); ctx.fillRect(g.x, g.y, g.w, g.h);
            ctx.strokeStyle = rgb(cBlueHi, 0.22); ctx.lineWidth = 1;
            for (q = cell / 2; q < g.w / 2; q += cell) { line(ctx, mx + q, g.y, mx + q, g.y + g.h); line(ctx, mx - q, g.y, mx - q, g.y + g.h); }
            for (q = cell / 2; q < g.h / 2; q += cell) { line(ctx, g.x, my + q, g.x + g.w, my + q); line(ctx, g.x, my - q, g.x + g.w, my - q); }
            ctx.restore();
            caps(ctx, "RENDER " + Math.round(scale * 100) + "%", g.x + 12, g.y + 16, rgb(on && strain > 0.05 ? cBlueHi : cMid), "left");
            caps(ctx, fps + " FPS", g.x + g.w - 12, g.y + 16, rgb(!on && strain > 0.3 ? cRed : cInk), "right");
            var by = dy + dh + 40;
            caps(ctx, "GPU LOAD", dx, by - 13, rgb(cDim), "left");
            rr(ctx, dx, by, dw, 4, 2); ctx.fillStyle = rgb([28, 34, 46]); ctx.fill();
            rr(ctx, dx, by, dw * load, 4, 2); ctx.fillStyle = rgb(mix(cMid, cInk, strain)); ctx.fill();
        }

        // --- Gamma: the calibration card. Set it until the faintest mark is just visible. ---
        function drawGamma(ctx, w, h) {
            var gm = Math.max(0.25, Math.min(1.75, root.animValue || 1));
            var sx = 28, sy = 28, sw = w * 0.57, sh = h - 56, i;
            rr(ctx, sx, sy, sw, sh, 7); ctx.save(); ctx.clip();
            ctx.fillStyle = "#000000"; ctx.fillRect(sx, sy, sw, sh);
            var steps = 24;
            for (i = 0; i < steps; i++) {
                var lum = Math.round(Math.pow((i + 0.5) / steps, gm) * 255);
                ctx.fillStyle = "rgb(" + lum + "," + lum + "," + lum + ")";
                ctx.fillRect(sx + sw * i / steps, sy + sh - 14, sw / steps + 1, 14);
            }
            var stops = [0.035, 0.08, 0.18, 0.4, 1.0], n = stops.length, cell = sw / n, size = Math.min(cell * 0.62, sh * 0.4);
            for (i = 0; i < n; i++) {
                var cx = sx + cell * (i + 0.5), cy = sy + (sh - 14) * 0.5;
                ctx.globalAlpha = Math.pow(stops[i], gm);
                if (isImageLoaded(root.logoUrl)) ctx.drawImage(root.logoUrl, cx - size / 2, cy - size / 2, size, size);
                else { ctx.fillStyle = "#ffffff"; ctx.beginPath(); ctx.arc(cx, cy, size / 2, 0, Math.PI * 2); ctx.fill(); }
            }
            ctx.globalAlpha = 1; ctx.restore();
            rr(ctx, sx, sy, sw, sh, 7); ctx.strokeStyle = rgb(cHair, 0.07); ctx.lineWidth = 1; ctx.stroke();

            var gx = sx + sw + 34, gy = sy + 6, gw = w - gx - 30, gh = sh - 44;
            ctx.strokeStyle = rgb(cHair, 0.05); ctx.lineWidth = 1;
            for (i = 0; i <= 4; i++) { line(ctx, gx, gy + gh * i / 4, gx + gw, gy + gh * i / 4); line(ctx, gx + gw * i / 4, gy, gx + gw * i / 4, gy + gh); }
            ctx.save(); ctx.setLineDash([3, 5]); ctx.strokeStyle = rgb(cHair, 0.18); line(ctx, gx, gy + gh, gx + gw, gy); ctx.restore();
            ctx.beginPath();
            for (i = 0; i <= 48; i++) { var u = i / 48, yv = Math.pow(u, gm); i ? ctx.lineTo(gx + gw * u, gy + gh * (1 - yv)) : ctx.moveTo(gx + gw * u, gy + gh * (1 - yv)); }
            ctx.strokeStyle = rgb(cBlueHi); ctx.lineWidth = 2; ctx.stroke();
            text(ctx, gm.toFixed(2), gx + gw / 2, gy + gh + 24, 15, rgb(cInk));
        }

        // --- Volume: a level meter ---
        function drawVolume(ctx, w, h) {
            var vol = clamp01(root.animValue), n = 32, gap = 5, bw = 5, total = n * bw + (n - 1) * gap;
            var x0 = (w - total) / 2, cy = h * 0.44, maxH = 120;
            for (var i = 0; i < n; i++) {
                var u = (i + 0.5) / n, env = 0.22 + 0.78 * Math.pow(Math.sin(u * Math.PI * 0.5), 0.8), wob = 0.82 + 0.18 * Math.sin(i * 1.9) * Math.sin(i * 0.63 + 1);
                var bh = Math.max(6, maxH * env * wob), lit = clamp01(vol * n - i);
                rr(ctx, x0 + i * (bw + gap), cy - bh / 2, bw, bh, 2.5);
                ctx.fillStyle = rgb(mix([30, 36, 49], u > 0.86 ? cBlueHi : cSubFront, lit)); ctx.fill();
            }
            text(ctx, Math.round(vol * 100) + "%", w / 2, h - 58, 15, rgb(vol < 0.005 ? cDim : cInk));
            if (vol < 0.005) caps(ctx, "MUTED", w / 2, h - 34, rgb(cDim));
        }

        // --- Resolution: the shape of the picture inside an outline of the display, and how
        //     finely it is drawn. The shape is the aspect ratio and glides between ratios.
        //     The grid is the render size: fewer pixels are fewer, larger cells. ---
        function drawResolution(ctx, w, h) {
            var rw = Math.max(640, root.resWidth), rh = Math.max(480, root.resHeight);
            var nw = Math.max(1, root.nativeWidth), nh = Math.max(1, root.nativeHeight);
            var shape = root.shapeRatio > 0 ? root.shapeRatio : rw / rh, screen = nw / nh;
            var boxH = h * 0.50, boxW = boxH * screen;
            if (boxW > w * 0.58) { boxW = w * 0.58; boxH = boxW / screen; }
            var cx = w * 0.5, cy = h * 0.46;

            // the display
            ctx.save(); ctx.setLineDash([4, 4]); ctx.strokeStyle = "rgba(255,255,255,0.22)"; ctx.lineWidth = 1;
            ctx.strokeRect(cx - boxW / 2, cy - boxH / 2, boxW, boxH); ctx.restore();
            text(ctx, "your display", cx, cy - boxH / 2 - 12, 10, "rgba(255,255,255,0.30)");

            // what the game draws, at the same height, narrower by the ratio
            var innerH = boxH, innerW = Math.min(boxW, innerH * shape);
            monitor(ctx, cx - innerW / 2, cy - innerH / 2, innerW, innerH, "#0e1a2a");
            var gx = cx - innerW / 2 + 4, gy = cy - innerH / 2 + 4, gw = innerW - 8, gh = innerH - 8;
            var cell = gh / (12 * root.renderFrac), q;
            ctx.save(); ctx.beginPath(); ctx.rect(gx, gy, gw, gh); ctx.clip();
            ctx.strokeStyle = "rgba(61,136,196,0.25)"; ctx.lineWidth = 1;
            for (q = cell / 2; q < gw / 2; q += cell) { line(ctx, cx + q, gy, cx + q, gy + gh); line(ctx, cx - q, gy, cx - q, gy + gh); }
            for (q = cell / 2; q < gh / 2; q += cell) { line(ctx, gx, cy + q, gx + gw, cy + q); line(ctx, gx, cy - q, gx + gw, cy - q); }
            ctx.restore();

            var name = root.aspectName;
            // the stand reaches h*0.08 + 3 below the panel, so clear it
            if (name !== "") text(ctx, name, cx, cy + innerH / 2 + innerH * 0.08 + 22, 15, rgb(cBlue));
        }

        // The solid display this drawing has always used
        function monitor(ctx, x, y, w, h, screenColor) {
            rr(ctx, x, y, w, h, 4); ctx.fillStyle = "#2a3040"; ctx.fill();
            ctx.fillStyle = screenColor || "#0e1420";
            ctx.fillRect(x + 4, y + 4, w - 8, h - 8);
            ctx.fillStyle = "#2a3040";
            ctx.fillRect(x + w / 2 - w * 0.06, y + h, w * 0.12, h * 0.08);
            ctx.fillRect(x + w / 2 - w * 0.18, y + h + h * 0.08, w * 0.36, 3);
        }

        // --- Display mode: what the game's picture shares the screen with ---
        function drawDisplayMode(ctx, w, h) {
            var labels = ["FULLSCREEN", "BORDERLESS", "WINDOWED"], xs = [], dw = 152, dh = 92, gap = (w - dw * 3) / 4, y = (h - dh - 50) / 2;
            for (var i = 0; i < 3; i++) {
                var x = gap + i * (dw + gap), e = emph(i), g = display(ctx, x, y, dw, dh);
                xs.push(x + dw / 2);
                var fill = rgb(mix([74, 84, 104], cBlue, e), 0.45 + 0.20 * e), edge = rgb(mix([74, 84, 104], cBlueHi, e));
                ctx.lineWidth = 1;
                if (i === 0) { ctx.fillStyle = fill; ctx.fillRect(g.x, g.y, g.w, g.h); }
                else if (i === 1) {
                    ctx.fillStyle = fill; ctx.fillRect(g.x, g.y, g.w, g.h);
                    ctx.fillStyle = rgb([8, 10, 15], 0.78); ctx.fillRect(g.x, g.y + g.h - 9, g.w, 9);
                    ctx.fillStyle = rgb(cHair, 0.30); for (var d = 0; d < 3; d++) ctx.fillRect(g.x + 6 + d * 8, g.y + g.h - 6, 4, 3);
                } else {
                    var wx = g.x + g.w * 0.16, wy = g.y + g.h * 0.14, ww = g.w * 0.68, wh = g.h * 0.70;
                    ctx.fillStyle = rgb([58, 66, 84]); ctx.fillRect(wx, wy, ww, 8);
                    ctx.fillStyle = fill; ctx.fillRect(wx, wy + 8, ww, wh - 8);
                    ctx.strokeStyle = edge; ctx.strokeRect(wx + 0.5, wy + 0.5, ww - 1, wh - 1);
                }
            }
            stateLabels(ctx, labels, xs, y + dh + 40);
        }

        // --- Stretched: a 4:3 picture on a wide display. The circle is what gives it away. ---
        function drawStretched(ctx, w, h) {
            var dw = 330, dh = 186, x = (w - dw) / 2, y = (h - dh - 50) / 2, g = display(ctx, x, y, dw, dh);
            var t = clamp01(root.statePos), narrow = g.h * 4 / 3, iw = narrow + (g.w - narrow) * t, ix = g.x + (g.w - iw) / 2;
            pixelGrid(ctx, ix, g.y, iw, g.h, g.h / 8, 0.22);
            ctx.save(); ctx.translate(ix + iw / 2, g.y + g.h / 2); ctx.scale(iw / narrow, 1);
            ctx.beginPath(); ctx.arc(0, 0, g.h * 0.27, 0, Math.PI * 2); ctx.restore();
            ctx.strokeStyle = rgb(cInk, 0.9); ctx.lineWidth = 1.5; ctx.stroke();
            stateLabels(ctx, ["OFF", "ON"], [w * 0.42, w * 0.58], y + dh + 40);
        }

        // --- V-Sync: diagonal bars scroll across the display. Off, the top of one frame
        //     meets the bottom of the frame before at a tear line; double buffered paces
        //     with a hitch; triple is smooth. ---
        function drawVsync(ctx, w, h, v) {
            var dw = 330, dh = 186, g = display(ctx, (w - dw) / 2, (h - dh) / 2 - 8, dw, dh);
            var mx = g.x, my = g.y, mw = g.w, mh = g.h;
            ctx.save(); ctx.beginPath(); ctx.rect(mx, my, mw, mh); ctx.clip();
            ctx.fillStyle = rgb(cBlue, 0.10); ctx.fillRect(mx, my, mw, mh);
            var tt = root.now, scroll;
            if (v === "1") { var q = (tt * 8) % 1; scroll = (Math.floor(tt * 8) + (q < 0.6 ? q / 0.6 : 1)) * 12; }
            else scroll = tt * 96;
            function scene(offset, y0, y1) {
                for (var i = -6; i < 14; i++) {
                    var x = mx + i * 48 + (offset % 96);
                    ctx.fillStyle = rgb(cBlue, i % 2 === 0 ? 0.62 : 0.22);
                    ctx.beginPath(); ctx.moveTo(x, y0); ctx.lineTo(x + 30, y0); ctx.lineTo(x + 30 + (y1 - y0) * 0.4, y1); ctx.lineTo(x + (y1 - y0) * 0.4, y1); ctx.closePath(); ctx.fill();
                }
            }
            if (v === "0") {
                var tearY = my + mh * (0.42 + 0.22 * Math.sin(tt * Math.PI * 2));
                scene(scroll, my, tearY); scene(scroll - 24, tearY, my + mh);
                ctx.strokeStyle = rgb(cRed); ctx.lineWidth = 1.5; ctx.setLineDash([4, 3]);
                line(ctx, mx, tearY, mx + mw, tearY); ctx.setLineDash([]);
            } else scene(scroll, my, my + mh);
            ctx.restore();
        }

        // --- Backbuffer and Reflex: a click, the GPU, the queue it waits in, the display.
        //     Only the chosen state is drawn; the queue is as long as the value makes it. ---
        function drawBackbuffer(ctx, w, h, two) { pipelineLane(ctx, w, h * 0.5, two ? 2 : 1, two ? "2 BUFFERS" : "1 BUFFER"); }
        function drawReflex(ctx, w, h, on) { pipelineLane(ctx, w, h * 0.5, on ? 0 : 2, on ? "REFLEX ON" : "REFLEX OFF"); }
        function pipelineLane(ctx, w, cy, slots, title) {
            var fw = 72, fh = 46, gap = 20;
            var mouseX = 40, gpuX = 92, dispW = 128, dispX = w - dispW - 44;
            var qx0 = gpuX + fw + gap, stops = [gpuX], s;
            for (s = 0; s < slots; s++) stops.push(qx0 + s * (fw + gap));
            stops.push(dispX + 20);
            // stations
            caps(ctx, "GPU", gpuX + fw / 2, cy - fh / 2 - 18, rgb(cDim), "center");
            for (s = 0; s < slots; s++) { rr(ctx, qx0 + s * (fw + gap) - 4, cy - fh / 2 - 6, fw + 8, fh + 12, 6); ctx.fillStyle = rgb([22, 27, 38]); ctx.fill(); ctx.strokeStyle = rgb(cHair, 0.07); ctx.lineWidth = 1; ctx.stroke(); }
            var tx = slots > 0 ? qx0 + (slots * (fw + gap) - gap) / 2 : (gpuX + fw + dispX) / 2;
            caps(ctx, title, tx, cy - fh / 2 - 18, rgb(cInk), "center");
            var gd = display(ctx, dispX, cy - 40, dispW, 80);
            ctx.fillStyle = rgb(cBlue, 0.10); ctx.fillRect(gd.x, gd.y, gd.w, gd.h);
            // mouse
            ctx.save(); ctx.translate(mouseX, cy + 2);
            ctx.fillStyle = rgb(cInk); ctx.beginPath(); ctx.moveTo(0, -10); ctx.lineTo(0, 7); ctx.lineTo(4, 3); ctx.lineTo(7, 10); ctx.lineTo(10, 8); ctx.lineTo(7, 2); ctx.lineTo(12, 1); ctx.closePath(); ctx.fill();
            ctx.restore();
            // frames march in lock-step: one hop per tick; the click frame is blue
            var nStops = stops.length, ticksPerLoop = 8;
            var tick = Math.floor(root.now * ticksPerLoop), frac = (root.now * ticksPerLoop) % 1;
            var ease = frac < 0.6 ? 0 : (frac - 0.6) / 0.4;
            for (var f = 0; f < ticksPerLoop; f++) {           // frame f was rendered at tick f
                var pos = tick - f;                              // how many hops it has made
                if (pos < 0 || pos > nStops - 1) continue;
                var isClick = f === 1;
                var from = stops[Math.min(pos, nStops - 1)], to = stops[Math.min(pos + 1, nStops - 1)];
                if (pos >= nStops - 1) {
                    if (isClick) { ctx.fillStyle = rgb(cBlue, 0.85); ctx.fillRect(gd.x, gd.y, gd.w, gd.h); ctx.fillStyle = rgb(cInk); ctx.beginPath(); ctx.arc(gd.x + gd.w / 2, gd.y + gd.h / 2, 7, 0, Math.PI * 2); ctx.fill(); }
                    continue;
                }
                var x = from + (to - from) * ease;
                rr(ctx, x, cy - fh / 2, fw, fh, 5); ctx.fillStyle = isClick ? rgb(cBlue) : rgb(cSide); ctx.fill();
                if (isClick) { ctx.fillStyle = rgb(cInk); ctx.beginPath(); ctx.arc(x + fw / 2, cy, 5, 0, Math.PI * 2); ctx.fill(); }
            }
            // click pulse when frame 1 is rendered
            if (tick === 1) { ctx.strokeStyle = rgb(cBlueHi, 1 - frac); ctx.lineWidth = 2; ctx.beginPath(); ctx.arc(mouseX + 4, cy + 2, 6 + frac * 30, 0, Math.PI * 2); ctx.stroke(); }
        }

        // ======================= the two scenes =======================
        // Breakable Debris and Ragdoll Count, as they were drawn before the preview overhaul:
        // a small ground, a crate that breaks, bodies that stay or go. Kept as they were
        // because they were liked as they were.
        function makeScene(w, h) {
            var S = w * 0.15;
            return {
                S: S, ox: w * 0.16, oy: h * 0.9,
                lx: -1.25, ly: -0.55,
                p: function (x, y, z) { return [this.ox + (x + y * 0.62) * this.S, this.oy - (y * 0.36 + z) * this.S]; }
            };
        }
        function hull(pts) {
            pts = pts.slice().sort(function (a, b) { return a[0] === b[0] ? a[1] - b[1] : a[0] - b[0]; });
            function cross(o, a, b) { return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]); }
            var lower = [], upper = [], i;
            for (i = 0; i < pts.length; i++) { while (lower.length >= 2 && cross(lower[lower.length - 2], lower[lower.length - 1], pts[i]) <= 0) lower.pop(); lower.push(pts[i]); }
            for (i = pts.length - 1; i >= 0; i--) { while (upper.length >= 2 && cross(upper[upper.length - 2], upper[upper.length - 1], pts[i]) <= 0) upper.pop(); upper.push(pts[i]); }
            upper.pop(); lower.pop(); return lower.concat(upper);
        }
        function polyPath(ctx, poly) { ctx.beginPath(); for (var i = 0; i < poly.length; i++) i ? ctx.lineTo(poly[i][0], poly[i][1]) : ctx.moveTo(poly[i][0], poly[i][1]); ctx.closePath(); }
        function sceneGround(ctx, sc, w, h) {
            var g = ctx.createLinearGradient(0, h * 0.35, 0, h);
            g.addColorStop(0, "#1c222d"); g.addColorStop(1, "#343c4a");
            ctx.fillStyle = g; ctx.fillRect(0, 0, w, h);
            ctx.strokeStyle = "rgba(255,255,255,0.06)"; ctx.lineWidth = 1;
            for (var i = -2; i <= 9; i++) {
                var a = sc.p(i, -1, 0), b = sc.p(i, 9, 0); ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke();
                a = sc.p(-2, i, 0); b = sc.p(9, i, 0); ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke();
            }
        }
        function boxShadow(ctx, sc, x, y, z, bw, bd, bh, mode, alpha) {
            var corners = [[x, y], [x + bw, y], [x + bw, y + bd], [x, y + bd]], pts = [];
            for (var i = 0; i < 4; i++) { pts.push(sc.p(corners[i][0], corners[i][1], 0)); pts.push(sc.p(corners[i][0] + sc.lx * bh, corners[i][1] + sc.ly * bh, 0)); }
            polyPath(ctx, hull(pts)); ctx.fillStyle = "rgba(0,0,0," + alpha + ")"; ctx.fill();
        }
        function box(ctx, sc, x, y, z, bw, bd, bh, tint) {
            var t = tint || [150, 156, 170];
            function col(m) { return "rgb(" + Math.round(t[0] * m) + "," + Math.round(t[1] * m) + "," + Math.round(t[2] * m) + ")"; }
            var p = function (a, b, c) { return sc.p(a, b, c); };
            var a = p(x, y, z + bh), b = p(x + bw, y, z + bh), c = p(x + bw, y + bd, z + bh), d = p(x, y + bd, z + bh);
            ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.lineTo(c[0], c[1]); ctx.lineTo(d[0], d[1]); ctx.closePath(); ctx.fillStyle = col(1.0); ctx.fill();
            var e = p(x, y, z), f = p(x + bw, y, z);
            ctx.beginPath(); ctx.moveTo(e[0], e[1]); ctx.lineTo(f[0], f[1]); ctx.lineTo(b[0], b[1]); ctx.lineTo(a[0], a[1]); ctx.closePath(); ctx.fillStyle = col(0.72); ctx.fill();
            var g = p(x + bw, y + bd, z);
            ctx.beginPath(); ctx.moveTo(f[0], f[1]); ctx.lineTo(g[0], g[1]); ctx.lineTo(c[0], c[1]); ctx.lineTo(b[0], b[1]); ctx.closePath(); ctx.fillStyle = col(0.5); ctx.fill();
            ctx.strokeStyle = "rgba(0,0,0,0.25)"; ctx.lineWidth = 1;
            ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.lineTo(f[0], f[1]); ctx.stroke();
            ctx.beginPath(); ctx.moveTo(b[0], b[1]); ctx.lineTo(c[0], c[1]); ctx.stroke();
        }
        function crate(ctx, sc, x, y, bw, bd, bh) {
            box(ctx, sc, x, y, 0, bw, bd, bh, [176, 138, 92]);
            var a = sc.p(x, y, bh * 0.5), b = sc.p(x + bw, y, bh * 0.5);
            ctx.strokeStyle = "rgba(60,40,20,0.45)"; ctx.lineWidth = 1.2;
            ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke();
            a = sc.p(x + bw, y, bh * 0.5); b = sc.p(x + bw, y + bd, bh * 0.5);
            ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke();
            ctx.fillStyle = "rgba(50,35,18,0.6)";
            var bolts = [[0.12, 0.12], [0.88, 0.12], [0.12, 0.88], [0.88, 0.88]];
            for (var i = 0; i < 4; i++) { var q = sc.p(x + bw * bolts[i][0], y, bh * bolts[i][1]); ctx.beginPath(); ctx.arc(q[0], q[1], Math.max(1.2, sc.S * 0.025), 0, Math.PI * 2); ctx.fill(); }
        }

        // Breakable debris: the crate breaks either way; with debris on it throws chunks, off it just goes. Loops.
        function drawGibs(ctx, w, h, on) {
            var sc = makeScene(w, h); sc.ox = w * 0.26; sc.oy = h * 0.88;
            sceneGround(ctx, sc, w, h);
            var ph = (root.now) % 1;
            var bx = 1.4, by = 1.2, bs = 1.0;
            if (ph < 0.3) {
                boxShadow(ctx, sc, bx, by, 0, bs, bs, bs, "sharp", 0.5);
                crate(ctx, sc, bx, by, bs, bs, bs);
                return;
            }
            var p = Math.min(1, (ph - 0.3) / 0.4);            // break plays over 40% of the loop, then holds empty
            var c0 = sc.p(bx + bs / 2, by + bs / 2, bs * 0.5);
            if (!on) return;                                      // no gibs: it's just gone
            var flash = Math.max(0, 1 - p * 5);
            if (flash > 0) { var g = ctx.createRadialGradient(c0[0], c0[1], 2, c0[0], c0[1], 70); g.addColorStop(0, "rgba(255,230,190," + (flash * 0.8) + ")"); g.addColorStop(1, "rgba(255,200,120,0)"); ctx.fillStyle = g; ctx.fillRect(c0[0] - 80, c0[1] - 80, 160, 160); }
            var rnd = seeded(77), chunks = [];
            var n = 2, cs = bs / n;
            for (var i = 0; i < n; i++) for (var j = 0; j < n; j++) for (var k = 0; k < n; k++) {
                // radial: each chunk flies away from the crate centre, so they never cross
                var dx = (i - 0.5) * 2, dy = (j - 0.5) * 2, mag = 0.9 + rnd() * 0.9;
                var ease = 1 - Math.pow(1 - p, 2);
                var x = bx + i * cs + dx * mag * ease, y = by + j * cs + dy * mag * ease;
                var up = 0.9 + rnd() * 1.1, z = k * cs + up * p * 2.2 - 3.6 * p * p; if (z < 0) z = 0;
                var spin = rnd() < 0.5;
                chunks.push({ x: x, y: y, z: z, s: cs * 0.62, r: spin });
            }
            for (i = 0; i < 10; i++) {
                var sa = rnd() * Math.PI * 2, sd = (0.8 + rnd() * 1.6) * (1 - Math.pow(1 - p, 2)), sz = 0.07 + rnd() * 0.08;
                var szz = (1.2 + rnd() * 1.4) * p - 3.2 * p * p; if (szz < 0) szz = 0;
                chunks.push({ x: bx + 0.5 + Math.cos(sa) * sd, y: by + 0.5 + Math.sin(sa) * sd, z: szz, s: sz });
            }
            chunks.sort(function (a, b) { return (b.y - a.y) || (a.z - b.z); });
            for (i = 0; i < chunks.length; i++) { var c = chunks[i]; if (c.z < 0.02) { var fp = [sc.p(c.x, c.y, 0), sc.p(c.x + c.s, c.y, 0), sc.p(c.x + c.s, c.y + c.s, 0), sc.p(c.x, c.y + c.s, 0)]; polyPath(ctx, fp); ctx.fillStyle = "rgba(0,0,0,0.3)"; ctx.fill(); } }
            for (i = 0; i < chunks.length; i++) { c = chunks[i]; box(ctx, sc, c.x, c.y, c.z, c.s, c.s, c.s * (c.r ? 0.6 : 1), [176, 138, 92]); }
        }

        // Ragdoll count: bodies on the ground; N stay, the rest are gone
        function drawRagdolls(ctx, w, h) {
            var n = Math.round(Math.max(0, Math.min(8, root.numValue)));
            var sc = makeScene(w, h); sc.ox = w * 0.14; sc.oy = h * 0.92; sc.S = w * 0.095;
            sceneGround(ctx, sc, w, h);
            var rnd = seeded(5), spots = [];
            for (var i = 0; i < 8; i++) spots.push({ x: 0.2 + (i % 4) * 1.35 + rnd() * 0.5, y: 0.6 + Math.floor(i / 4) * 2.2 + rnd() * 1.2, a: rnd() * 0.9 - 0.45 });
            spots.sort(function (p, q) { return q.y - p.y; });
            for (i = 0; i < spots.length; i++) {
                var o = spots[i], active = i < n, p = sc.p(o.x, o.y, 0.12);
                ctx.save(); ctx.translate(p[0], p[1]); ctx.rotate(o.a);
                if (active) {
                    ctx.fillStyle = "rgba(0,0,0,0.35)"; rr(ctx, -30, -6, 62, 16, 8); ctx.fill();
                    ctx.fillStyle = "#c8742c"; rr(ctx, -26, -9, 40, 15, 7); ctx.fill();
                    ctx.beginPath(); ctx.arc(-32, -2, 7, 0, Math.PI * 2); ctx.fill();
                    ctx.fillStyle = "#a35c22"; ctx.save(); ctx.rotate(0.35); rr(ctx, 12, -6, 24, 8, 4); ctx.fill(); ctx.restore();
                    ctx.save(); ctx.rotate(-0.15); rr(ctx, 12, 0, 26, 8, 4); ctx.fill(); ctx.restore();
                } else {
                    ctx.strokeStyle = "rgba(255,255,255,0.07)"; ctx.lineWidth = 1; rr(ctx, -30, -8, 62, 18, 9); ctx.stroke();
                }
                ctx.restore();
            }
        }

        // --- Reticle colour, judged against a light ground and a dark one ---
        function drawReticle(ctx, w, h, v) {
            var parts = (v || "255 255 255").split(" ");
            var col = "rgb(" + (parseInt(parts[0]) || 0) + "," + (parseInt(parts[1]) || 0) + "," + (parseInt(parts[2]) || 0) + ")";
            ctx.fillStyle = rgb([150, 158, 172]); ctx.fillRect(0, 0, w / 2, h);
            ctx.fillStyle = rgb([24, 29, 39]); ctx.fillRect(w / 2, 0, w / 2, h);
            for (var s = 0; s < 2; s++) {
                var cx = w * (0.25 + 0.5 * s), cy = h / 2, gap = 7, len = 13;
                for (var pass = 0; pass < 2; pass++) {
                    ctx.strokeStyle = pass === 0 ? "rgba(0,0,0,0.7)" : col; ctx.lineWidth = pass === 0 ? 4 : 2; ctx.lineCap = "butt";
                    ctx.beginPath();
                    ctx.moveTo(cx - gap - len, cy); ctx.lineTo(cx - gap, cy); ctx.moveTo(cx + gap, cy); ctx.lineTo(cx + gap + len, cy);
                    ctx.moveTo(cx, cy - gap - len); ctx.lineTo(cx, cy - gap); ctx.moveTo(cx, cy + gap); ctx.lineTo(cx, cy + gap + len);
                    ctx.stroke();
                    ctx.fillStyle = pass === 0 ? "rgba(0,0,0,0.7)" : col;
                    ctx.beginPath(); ctx.arc(cx, cy, pass === 0 ? 2.6 : 1.6, 0, Math.PI * 2); ctx.fill();
                }
            }
        }
    }
}
