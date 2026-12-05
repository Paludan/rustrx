// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// A message's code (the author's spec, 12-05). TimelineModel puts a code
// block between its own two marks (kCodeOpen, kCodeClose: tags it never
// makes from the text) with the code escaped and nothing else in it, and
// inline code as a bare <code>; MessageText.qml draws the parts.

var open = "<rustrx-code>"
var close = "</rustrx-code>"

// whether the text holds a code block (MessageText draws it; the message's
// one Label draws the rest, inline code as RichText)
function marked(html) {
    return String(html || "").indexOf(open) >= 0
}

// the code as it was sent, from its escaped form ("&amp;" last, so an
// escaped "&lt;" in the code stays as typed)
function unescaped(s) {
    return String(s).replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"")
                    .replace(/&apos;/g, "'").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&")
}

// whether a text part draws nothing (white space and tags around it, as
// between </p> and a block): left out, so no empty line shows
function blank(styled) {
    return styled.indexOf("<img") < 0 && styled.replace(/<[^>]*>/g, "").replace(/&nbsp;/g, " ").trim().length === 0
}

// a text part without the paragraph's open at its start and close at its
// end (and the white space there): a block starts on its own line anyway,
// and StyledText would draw each of them as an empty line beside the box
function trimmed(styled) {
    return styled.replace(/^\s+/, "").replace(/^<p>/, "").replace(/\s+$/, "").replace(/<\/p>$/, "")
}

// [{ code, text }]: a code part's text plain, a text part's as marked up
// (trimmed when there is a block)
function parts(html) {
    var s = String(html || ""), out = [], at = 0
    while (at < s.length) {
        var i = s.indexOf(open, at)
        if (i < 0) break
        var j = s.indexOf(close, i + open.length)
        if (j < 0) break
        var before = s.slice(at, i)
        if (!blank(before)) out.push({ code: false, text: trimmed(before) })
        out.push({ code: true, text: unescaped(s.slice(i + open.length, j)) })
        at = j + close.length
    }
    var rest = s.slice(at)
    if (!blank(rest)) out.push({ code: false, text: at > 0 ? trimmed(rest) : rest })
    return out
}

// whether a text (part) needs RichText: StyledText draws no background
function rich(text) {
    return String(text || "").indexOf("<code>") >= 0
}

// a text part with inline code as RichText: the code in its box colours
// and font, a space of the code's on each side; links in the link colour
// (RichText draws them blue, linkColor is StyledText's) and paragraphs
// without RichText's margins, so it reads as the StyledText rows do.
// look: { link, background, colour, font, size } (colours as "#rrggbb")
function richText(text, look) {
    var span = "<span style=\"background-color:" + look.background + ";color:" + look.colour
               + ";font-family:'" + look.font + "';font-size:" + look.size + "px\">&nbsp;"
    return text.replace(/<code>/g, span).replace(/<\/code>/g, "&nbsp;</span>")
               .split("<a href=\"").join("<a style=\"color:" + look.link + "\" href=\"")
               .replace(/<(p|h[1-6])>/g, "<$1 style=\"margin-top:0;margin-bottom:0\">")
}
