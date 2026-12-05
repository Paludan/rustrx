// SPDX-License-Identifier: GPL-3.0-or-later
//! One redaction step for every log line the core hands on (LogWriter):
//! what servers and serde can echo stays out of the debug log, what a log
//! is read for stays in (levels, targets, status codes, errcodes, room,
//! event and user ids, command names).
//!
//! - a URL's query and fragment
//! - the value after `access_token`, `refresh_token`, `token=`, `Bearer`,
//!   and a UIAA `session`, whatever its length
//! - a server's error body that is not the standard errcode and message
//!   (ruma's `Json(..)` and `NotJson { .. }`); the message cut to
//!   MAX_SERVER_MESSAGE characters
//! - serde's echo of a string value (`invalid type: string "..."`) and the
//!   value of a JSON `"body"` or `"formatted_body"`
//! - a path in the user's files (`/home/...`, `/run/media/...`): a file's
//!   name is the user's text (an upload that cannot be read names it)
//! - a place's coordinates after `geo:` (a location or live location
//!   event that an error or serde echoes)

const REDACTED: &str = "[redacted]";

/// A server's error message is kept to this many characters.
const MAX_SERVER_MESSAGE: usize = 120;

/// Keys whose value is a secret, matched without case; the value is the
/// run of token characters after them.
const SECRET_KEYS: [&str; 5] = ["access_token", "refresh_token", "token=", "bearer ", "session: some("];

/// Prefixes of a quoted text whose content goes.
const QUOTED_CONTENT: [&str; 6] = [
    "string \"",
    "\"body\":\"",
    "\"body\": \"",
    "\"formatted_body\":\"",
    "\"formatted_body\": \"",
    "bytes: b\"",
];

pub(crate) fn redact(line: &str) -> String {
    let line = cut_queries(line);
    let line = cut_error_bodies(&line);
    let line = mask_secrets(&line);
    let line = mask_quoted(&line);
    let line = cut_user_paths(&line);
    let line = cut_places(&line);
    cap_messages(&line)
}

/// `geo:52.5,13.4;u=12` becomes `geo:[redacted]`: the run of a geo URI's
/// characters after it, any case.
fn cut_places(s: &str) -> String {
    if !s.to_ascii_lowercase().contains("geo:") {
        return s.to_owned();
    }
    let lower = s.to_ascii_lowercase();
    let mut out = String::with_capacity(s.len());
    let mut at = 0;
    while let Some(found) = lower[at..].find("geo:") {
        let start = at + found + 4;
        out.push_str(&s[at..start]);
        let end = s[start..]
            .find(|c: char| !(c.is_ascii_alphanumeric() || "-+.,;=%".contains(c)))
            .map_or(s.len(), |e| start + e);
        if s[start..].starts_with(REDACTED) {
            out.push_str(REDACTED);
            at = start + REDACTED.len();
        } else {
            if end > start {
                out.push_str(REDACTED);
            }
            at = end;
        }
    }
    out.push_str(&s[at..]);
    out
}

/// Where a path to the user's files starts: these, at the line's start or
/// after a space, quote, bracket or `=`.
const USER_PATHS: [&str; 3] = ["/home/", "/run/media/", "/media/"];

/// A path in the user's files becomes `[path]`, up to `": "`, `" ("`, a
/// quote or the line's end (a file's name may hold spaces: more goes
/// rather than less).
fn cut_user_paths(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    loop {
        let start = USER_PATHS
            .iter()
            .flat_map(|p| rest.match_indices(p).map(|(i, _)| i))
            .filter(|&i| i == 0 || rest[..i].ends_with([' ', '"', '\'', '(', '[', '=', '{']))
            .min();
        let Some(start) = start else { break };
        let tail = &rest[start..];
        let end = [": ", " (", "\"", "'"].iter().filter_map(|t| tail.find(t)).min().unwrap_or(tail.len());
        out.push_str(&rest[..start]);
        // a panic's place in a crate's source on the build host stays
        if tail[..end].contains("/.cargo/") || tail[..end].contains("/.rustup/") {
            out.push_str(&tail[..end]);
        } else {
            out.push_str("[path]");
        }
        rest = &tail[end..];
    }
    out.push_str(rest);
    out
}

fn is_token_char(c: char) -> bool {
    c.is_ascii_alphanumeric() || "-._~+/=%".contains(c)
}

/// The end of a quoted text whose opening quote is just before `from`
/// (Rust's Debug and JSON escape a quote with a backslash): the index of
/// the closing quote, or the line's end.
fn quoted_end(s: &str, from: usize) -> usize {
    let mut escaped = false;
    for (i, c) in s[from..].char_indices() {
        match c {
            _ if escaped => escaped = false,
            '\\' => escaped = true,
            '"' => return from + i,
            _ => {}
        }
    }
    s.len()
}

/// `http(s)://host/path?query#fragment` keeps `http(s)://host/path`.
fn cut_queries(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(start) = ["https://", "http://"].iter().filter_map(|p| rest.find(p)).min() {
        let mut end = rest[start..]
            .find(|c: char| c.is_whitespace() || "\"'<>)]".contains(c))
            .map_or(rest.len(), |e| start + e);
        out.push_str(&rest[..start]);
        match rest[start..end].find(['?', '#']).map(|q| start + q + 1) {
            // cut already: a line redacted twice stays the same
            Some(q) if rest[q..].starts_with(REDACTED) => {
                end = q + REDACTED.len();
                out.push_str(&rest[start..end]);
            }
            Some(q) => {
                out.push_str(&rest[start..q]);
                out.push_str(REDACTED);
            }
            None => out.push_str(&rest[start..end]),
        }
        rest = &rest[end..];
    }
    out.push_str(rest);
    out
}

/// The index just past the bracket that closes the one at `open`, quoted
/// text skipped; the line's end when it never closes.
fn closing(s: &str, open: usize) -> usize {
    let mut depth = 0usize;
    let mut i = open;
    while i < s.len() {
        let c = s[i..].chars().next().unwrap_or(' ');
        match c {
            '"' => {
                i = quoted_end(s, i + 1);
            }
            '(' | '{' | '[' => depth += 1,
            ')' | '}' | ']' => {
                depth = depth.saturating_sub(1);
                if depth == 0 {
                    return i + 1;
                }
            }
            _ => {}
        }
        i += c.len_utf8();
    }
    s.len()
}

/// ruma's error bodies other than the standard one: `body: Json(..)`,
/// `body: NotJson { .. }`.
fn cut_error_bodies(s: &str) -> String {
    let mut out = s.to_owned();
    for marker in ["body: Json(", "body: NotJson {"] {
        let mut from = 0;
        while let Some(at) = out[from..].find(marker).map(|i| from + i) {
            let open = at + marker.len() - 1;
            let end = closing(&out, open);
            let kept = format!("body: {REDACTED}");
            out.replace_range(at..end, &kept);
            from = at + kept.len();
        }
    }
    out
}

fn mask_secrets(s: &str) -> String {
    let lower = s.to_ascii_lowercase();
    let mut out = String::with_capacity(s.len());
    let mut last = 0;
    let mut at = 0;
    while at < s.len() {
        let Some((key_at, key)) = SECRET_KEYS.iter().filter_map(|k| lower[at..].find(k).map(|i| (at + i, *k))).min() else {
            break;
        };
        // past separators and quotes to the value
        let mut v = key_at + key.len();
        while v < s.len() && s[v..].starts_with([' ', ':', '=', '"', '\'', '(']) {
            v += 1;
        }
        if lower[v..].starts_with("some(") {
            v += "some(".len();
            while v < s.len() && s[v..].starts_with(['"', '\'']) {
                v += 1;
            }
        }
        let end = s[v..].find(|c: char| !is_token_char(c)).map_or(s.len(), |e| v + e);
        if end > v {
            out.push_str(&s[last..v]);
            out.push_str(REDACTED);
            last = end;
        }
        at = end.max(key_at + key.len());
    }
    out.push_str(&s[last..]);
    out
}

fn mask_quoted(s: &str) -> String {
    let mut out = s.to_owned();
    for prefix in QUOTED_CONTENT {
        let mut from = 0;
        while let Some(at) = out[from..].find(prefix).map(|i| from + i) {
            let start = at + prefix.len();
            let end = quoted_end(&out, start);
            out.replace_range(start..end, REDACTED);
            from = start + REDACTED.len();
        }
    }
    out
}

/// A server's `message: "..."` cut to MAX_SERVER_MESSAGE characters.
fn cap_messages(s: &str) -> String {
    let mut out = s.to_owned();
    let mut from = 0;
    while let Some(at) = out[from..].find("message: \"").map(|i| from + i) {
        let start = at + "message: \"".len();
        let end = quoted_end(&out, start);
        from = match out[start..end].char_indices().nth(MAX_SERVER_MESSAGE) {
            Some((cut, _)) => {
                out.replace_range(start + cut..end, "…");
                start + cut + "…".len()
            }
            None => end,
        };
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    /// None of the probes reaches the log line; what a log is read for
    /// stays. Planted-bugs: return the line unchanged from `redact`; leave
    /// `bearer ` out of SECRET_KEYS (the Bearer probe stays).
    #[test]
    fn secrets_and_content_go_ids_and_codes_stay() {
        let cases: [(&str, &[&str], &[&str]); 10] = [
            // a link preview's failure: the previewed link is the query (link_preview.rs)
            (
                "ERROR matrix_sdk::http_client: Error while sending request: Reqwest(reqwest::Error { kind: Request, url: \"https://matrix.example.org/_matrix/client/v1/media/preview_url?url=https%3A%2F%2Fprobe.example%2FPROBE\", source: hyper::Error(Connect) })",
                &["PROBE", "probe.example", "url="],
                &["/_matrix/client/v1/media/preview_url?", "Connect"],
            ),
            (
                "ERROR matrix_sdk::http_client: Error while sending request: Reqwest(reqwest::Error { kind: Request, url: \"https://matrix.example.org/_matrix/client/v3/sync?since=s123_PROBE&timeout=30000\", source: hyper::Error(Connect) })",
                &["PROBE", "since=", "timeout="],
                &["https://matrix.example.org/_matrix/client/v3/sync?", "kind: Request", "Connect"],
            ),
            (
                "WARN rustrx: login: https://account.example.org/authorize?client_id=X&state=PROBE#frag",
                &["PROBE", "client_id", "frag"],
                &["https://account.example.org/authorize?"],
            ),
            ("INFO x: access_token=abcPROBE24charsxxxxxxxx next", &["PROBE"], &["access_token=", "next"]),
            ("INFO x: {\"access_token\":\"shortPROBE\",\"user_id\":\"@a:b.org\"}", &["PROBE"], &["@a:b.org"]),
            ("DEBUG x: Authorization: Bearer syt_PROBE_tok, room !r:b.org", &["PROBE"], &["Bearer", "!r:b.org"]),
            (
                "ERROR matrix_sdk::http_client: Error while sending request: Api(Server(MatrixError(Error { status_code: 400, body: Json(Object {\"errcode\": String(\"M_X\"), \"secret\": String(\"PROBE (with) } brackets\")}) })))",
                &["PROBE", "secret"],
                &["status_code: 400", "body: [redacted]"],
            ),
            (
                "ERROR matrix_sdk::http_client: Error while sending request: Api(Server(MatrixError(Error { status_code: 502, body: NotJson { bytes: b\"<html>PROBE\\\"</html>\", deserialization_error: Error(\"x\") } })))",
                &["PROBE", "html"],
                &["status_code: 502", "body: [redacted] })))"],
            ),
            (
                "WARN rustrx::core: cmd=send_text invalid type: string \"PROBE \\\"quoted\\\" text\", expected a boolean at line 1 column 40",
                &["PROBE", "quoted"],
                &["cmd=send_text", "invalid type: string", "expected a boolean", "column 40"],
            ),
            (
                "WARN x: event {\"type\":\"m.room.message\",\"content\":{\"body\":\"PROBE one\",\"formatted_body\": \"<b>PROBE</b>\"},\"event_id\":\"$e:b.org\"}",
                &["PROBE"],
                &["m.room.message", "$e:b.org", "\"body\":\"[redacted]\""],
            ),
        ];
        for (line, gone, kept) in cases {
            let out = redact(line);
            for g in gone {
                assert!(!out.contains(g), "{g:?} left in {out}");
            }
            for k in kept {
                assert!(out.contains(k), "{k:?} lost from {out}");
            }
        }
        // a file's path in a command's error: its name goes, the reason stays;
        // a URL's path is not a file's (planted-bug: drop the start check)
        let out = redact("WARN rustrx::core: cmd=send_file cannot read /home/defaultuser/Pictures/PROBE holiday.jpg: No such file");
        assert_eq!(out, "WARN rustrx::core: cmd=send_file cannot read [path]: No such file");
        assert_eq!(redact("x: /run/media/defaultuser/card/PROBE.mp4 is empty"), "x: [path]");
        // a panic in a crate keeps its place (planted-bug: cut it as well)
        let panic = "ERROR rustrx: panic: at /home/mo/.cargo/registry/src/index.crates.io-x/rqrr-0.11.0/src/lib.rs:42: oops";
        assert_eq!(redact(panic), panic);
        // a place's numbers go, wherever a geo: URI is echoed (planted-bug:
        // leave cut_places out of redact)
        assert_eq!(redact("WARN x: uri: \"geo:12.345678,-98.765432;u=12\" bad"), "WARN x: uri: \"geo:[redacted]\" bad");
        assert_eq!(redact("x: GEO:1.5,2.5 and geo:3,4"), "x: GEO:[redacted] and geo:[redacted]");
        assert_eq!(redact(&redact("x geo:1,2")), "x geo:[redacted]");
        assert_eq!(redact("geography: geo: none"), "geography: geo: none");
        let url = "x: https://example.org/home/a and \"/media/PROBE\" end";
        assert_eq!(redact(url), "x: https://example.org/home/a and \"[path]\" end");

        // the SDK's standard error: errcode and message stay, a long one is cut
        let standard = "ERROR matrix_sdk::http_client: Error while sending request: Api(Server(MatrixError(Error { status_code: 403, body: Standard(StandardErrorBody { kind: Forbidden, message: \"You are not invited to this room.\" }) })))";
        assert_eq!(redact(standard), standard);
        let long = format!("x: message: \"{}\" end", "ä".repeat(300));
        let out = redact(&long);
        assert!(out.contains(&format!("message: \"{}…\" end", "ä".repeat(MAX_SERVER_MESSAGE))), "{out}");
        // a UIAA session id
        let uiaa = "WARN x: Uiaa(UiaaInfo { flows: [], completed: [], params: None, session: Some(\"PROBEsession\"), auth_error: None })";
        assert!(!redact(uiaa).contains("PROBE"), "{}", redact(uiaa));
        // redacting twice changes nothing more
        for (line, _, _) in cases {
            assert_eq!(redact(&redact(line)), redact(line), "{line}");
        }
        // it runs where a panic would end the app (a command's log line):
        // no cut of a line, at any character, makes it panic
        let edges = ["message: \"äö", "string \"ä\\", "access_token", "Bearer ", "body: Json(Object {\"", "https://ä.example/x?ä#", "\"body\":\"\\"];
        for line in cases.iter().map(|c| c.0).chain(edges) {
            for (i, _) in line.char_indices().chain([(line.len(), ' ')]) {
                redact(&line[..i]);
                redact(&line[i..]);
            }
        }
        // ordinary lines pass as they are
        for plain in [
            "INFO rustrx::core::sync: sync: 12 rooms, 3 invites",
            "WARN rustrx::core: tokens refreshed",
            "WARN rustrx::core: cmd=open_room not logged in",
            "ERROR matrix_sdk::http_client: Error while sending request: Api(Server(MatrixError(Error { status_code: 401, body: Standard(StandardErrorBody { kind: UnknownToken(UnknownTokenErrorData { soft_logout: false }), message: \"Token is not active\" }) })))",
        ] {
            assert_eq!(redact(plain), plain);
        }
    }
}
