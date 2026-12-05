// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * Frame script for the call page's WebView (runs in the content process).
 * Element Call talks the Matrix widget API by postMessage to its "parent",
 * which in a dedicated WebView is its own window: its requests and its
 * answers go to the app (and on to the SDK's widget driver), the driver's
 * requests and answers are posted into the page.
 */
const ORIGIN = "https://call.element.io";

// What Element Call needs and Gecko 115 lacks, defined in the page before
// its own scripts run. Intl.Segmenter came with Firefox 125; this one cuts
// graphemes by code point and words at spaces, which is what a call page
// needs it for (initials, trimming names).
const POLYFILL = "(" + function () {
    if (typeof Intl === "undefined" || Intl.Segmenter) return;
    function Segmenter(locale, options) {
        this.granularity = (options && options.granularity) || "grapheme";
        this.locale = Array.isArray(locale) ? locale[0] : (locale || "en");
    }
    Segmenter.prototype.resolvedOptions = function () {
        return { locale: this.locale, granularity: this.granularity };
    };
    Segmenter.prototype.segment = function (input) {
        input = String(input);
        var parts = [], i = 0;
        if (this.granularity === "word" || this.granularity === "sentence") {
            var re = this.granularity === "word" ? /(\s+|[^\s\w]|\w+)/gu : /[^.!?]+[.!?]*\s*/g, m;
            while ((m = re.exec(input)) !== null) {
                if (m[0].length === 0) { re.lastIndex++; continue; }
                parts.push({ segment: m[0], index: m.index, input: input, isWordLike: /\w/u.test(m[0]) });
            }
        } else {
            Array.from(input).forEach(function (ch) {
                parts.push({ segment: ch, index: i, input: input });
                i += ch.length;
            });
        }
        var segments = {
            containing: function (index) {
                for (var k = 0; k < parts.length; k++)
                    if (index >= parts[k].index && index < parts[k].index + parts[k].segment.length) return parts[k];
                return undefined;
            }
        };
        segments[Symbol.iterator] = function () { return parts[Symbol.iterator](); };
        return segments;
    };
    Segmenter.supportedLocalesOf = function (l) { return Array.isArray(l) ? l : (l ? [l] : []); };
    Object.defineProperty(Intl, "Segmenter", { value: Segmenter, writable: true, configurable: true });
} + ")();"
// The page's own errors and warnings, handed to the frame script as an
// event (the engine's console service does not see them), and once which
// of the features per-participant encryption needs are there.
+ "(" + function () {
    function report(level, text) {
        try { window.dispatchEvent(new CustomEvent("rustrx-console", { detail: level + "|" + String(text).slice(0, 800) })); } catch (e) {}
    }
    function show(x) {
        try {
            if (x instanceof Error) return x.name + ": " + x.message + " @ " + String(x.stack || "").split("\n").slice(0, 3).join(" | ");
            return typeof x === "object" ? JSON.stringify(x) : String(x);
        } catch (e) { return String(x); }
    }
    ["error", "warn"].forEach(function (level) {
        var orig = console[level];
        console[level] = function () {
            report(level, Array.prototype.map.call(arguments, show).join(" "));
            return orig.apply(console, arguments);
        };
    });
    window.addEventListener("error", function (e) { report("uncaught", show(e.error || e.message)); });
    window.addEventListener("unhandledrejection", function (e) { report("rejection", show(e.reason)); });
    report("features", "RTCRtpScriptTransform=" + (typeof RTCRtpScriptTransform)
        + " sender.transform=" + (typeof RTCRtpSender !== "undefined" && "transform" in RTCRtpSender.prototype)
        + " createEncodedStreams=" + (typeof RTCRtpSender !== "undefined" && "createEncodedStreams" in RTCRtpSender.prototype)
        + " Worker=" + (typeof Worker));
} + ")();"
// Element Call's minimise button (and Escape) call the host app's
// window.controls.onBackButtonPressed, which Element X answers with its
// picture-in-picture and the room's chat. Element Call sets
// window.controls itself as it starts; the hook goes onto it there.
+ "(" + function () {
    var controls;
    function minimise() { window.dispatchEvent(new CustomEvent("rustrx-minimise")); }
    Object.defineProperty(window, "controls", {
        configurable: true,
        get: function () { return controls; },
        set: function (c) {
            controls = c;
            if (c && typeof c === "object" && !c.onBackButtonPressed) c.onBackButtonPressed = minimise;
        }
    });
} + ")();"
// An opaque page (the author, 12-05): Element Call's own dark colour under
// all of it. Its page is transparent for the host to show through, and the
// Gecko 153 add-on then showed frames it never drew (garbage on the C2)
// while the call rang.
+ "(" + function () {
    function paint() {
        var s = document.createElement("style");
        s.textContent = "html, body, #root { background-color: #101317 !important; }";
        (document.head || document.documentElement).appendChild(s);
    }
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", paint);
    else paint();
} + ")();"
// Element Call turns on only devices it has seen by name, and the engine
// names them only after a first capture in the page: with the call page's
// grant (CallPage.qml) no prompt ever comes, so its microphone and camera
// buttons stayed off and greyed in a connected call (both phones, 12-05).
// When it joins (its io.element.join, which it posts to its own window):
// one short capture of the microphone, stopped at once; then the call page
// takes the view out of view and back for a moment, after which Element
// Call lists the devices again, now by name, and turns them on (measured on
// the C2: a "devicechange" or "visibilitychange" sent from the page did not
// do it; at the page's load it was not listening yet).
+ "(" + function () {
    var md = navigator.mediaDevices;
    if (!md || !md.getUserMedia) return;
    var done = false;
    window.addEventListener("message", function (e) {
        var m = e.data;
        if (done || !m || m.api !== "fromWidget" || m.action !== "io.element.join" || m.response !== undefined) return;
        done = true;
        md.getUserMedia({ audio: true }).then(function (stream) {
            stream.getTracks().forEach(function (t) { t.stop(); });
            // the engine tells the page of the named devices only when the
            // view comes back into view: the call page does that (CallPage.qml)
            window.dispatchEvent(new CustomEvent("rustrx-probed"));
        }, function () {});
    });
} + ")();";

// A line for the debug log, which a user shares: capped (a flood would push
// everything else out), cut short, and without what tends to be private in
// a call page's messages: query strings (tokens) and long opaque runs (keys,
// ids). Element Call's own text can still name people: CallPage.qml keeps
// it out of the log and notes only that an error came.
var sentToLog = 0;
function forward(level, text) {
    if (sentToLog++ > 2000) return;
    var t = String(text).slice(0, 600).replace(/\?[^\s"']*/g, "?…").replace(/[A-Za-z0-9+\/=_-]{40,}/g, "…");
    try { sendAsyncMessage("rustrx:console", { level: level, text: t }); } catch (e) {}
}

// the page's own console lines, from Element Call only
addEventListener("rustrx-console", function (e) {
    var t = e.target, win = t && (t.ownerGlobal || t.defaultView || t);
    if (!win || !win.location || win.location.origin !== ORIGIN) return;
    var d = String(Components.utils.waiveXrays(e).detail || "");
    var i = d.indexOf("|");
    forward(d.slice(0, i), d.slice(i + 1));
}, true, true);

// the capture that names the devices is done, from Element Call only
addEventListener("rustrx-probed", function (e) {
    var t = e.target, win = t && (t.ownerGlobal || t.defaultView || t);
    if (!win || !win.location || win.location.origin !== ORIGIN) return;
    sendAsyncMessage("rustrx:probed", {});
}, true, true);

// the minimise button, from Element Call only
addEventListener("rustrx-minimise", function (e) {
    var t = e.target, win = t && (t.ownerGlobal || t.defaultView || t);
    if (!win || !win.location || win.location.origin !== ORIGIN) return;
    sendAsyncMessage("rustrx:minimise", {});
}, true, true);

addEventListener("DOMWindowCreated", function (e) {
    var win = e.target && e.target.defaultView;
    if (!win || !win.location || win.location.origin !== ORIGIN) return;
    try {
        win.wrappedJSObject.eval(POLYFILL);
    } catch (err) {
        try { sendAsyncMessage("rustrx:console", { level: "bridge", text: "polyfill: " + err }); } catch (e2) {}
    }
}, true);

addEventListener("message", function (e) {
    if (!content || e.origin !== ORIGIN) return;
    var m;
    try {
        m = JSON.parse(JSON.stringify(Components.utils.waiveXrays(e.data)));
    } catch (err) {
        return;
    }
    if (!m || typeof m.api !== "string") return;
    // what the page sends: its own requests, and its answers to ours
    var fromPage = (m.api === "fromWidget" && m.response === undefined)
            || (m.api === "toWidget" && m.response !== undefined);
    if (!fromPage) return;   // our own messages, echoed back by postMessage
    if (m.api === "fromWidget" && (m.action === "io.element.close" || m.action === "im.vector.hangup"))
        sendAsyncMessage("rustrx:close", {});
    sendAsyncMessage("rustrx:fromWidget", { data: JSON.stringify(m) });
}, true, true);

addMessageListener("rustrx:toWidget", function (msg) {
    if (!content) return;
    var m = JSON.parse(msg.data.data);
    content.postMessage(Components.utils.cloneInto(m, content), ORIGIN);
});

// Element Call's errors and warnings, and the engine's script errors, for
// the debug log: what a call that fails says about it
(function () {
    try {
        Services.obs.addObserver({
            observe: function (subject) {
                var m = subject.wrappedJSObject;
                if (!m || (m.level !== "error" && m.level !== "warn")) return;
                var args = [];
                for (var i = 0; m.arguments && i < m.arguments.length; i++) {
                    try { args.push(typeof m.arguments[i] === "object" ? JSON.stringify(m.arguments[i]) : String(m.arguments[i])); }
                    catch (e) { args.push(String(m.arguments[i])); }
                }
                forward(m.level, args.join(" "));
            }
        }, "console-api-log-event");
    } catch (e) { forward("bridge", "no console observer: " + e); }
    try {
        Services.console.registerListener({
            observe: function (m) {
                if (m instanceof Components.interfaces.nsIScriptError)
                    forward("script", m.errorMessage + " (" + m.sourceName + ":" + m.lineNumber + ")");
            }
        });
    } catch (e) { forward("bridge", "no console listener: " + e); }
    forward("bridge", "loaded");
})();
