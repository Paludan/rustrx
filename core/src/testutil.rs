// SPDX-License-Identifier: GPL-3.0-or-later
//! Helpers the core's tests share.

use std::path::PathBuf;

/// The test's own path under the system's temporary folder,
/// `rustrx-<name>-<pid>`, with nothing left from an earlier run. Each test
/// takes a name no other test uses: cargo runs them on parallel threads of
/// one process, so a shared folder would be emptied under another test.
pub(crate) fn test_path(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("rustrx-{name}-{}", std::process::id()));
    std::fs::remove_dir_all(&d).ok();
    d
}

/// [`test_path`], made as an empty folder.
pub(crate) fn test_dir(name: &str) -> PathBuf {
    let d = test_path(name);
    std::fs::create_dir_all(&d).unwrap();
    d
}

/// The process's peak resident memory (VmHWM) in KiB.
pub(crate) fn peak_kib() -> u64 {
    let s = std::fs::read_to_string("/proc/self/status").unwrap();
    s.lines().find(|l| l.starts_with("VmHWM:")).and_then(|l| l.split_whitespace().nth(1)).unwrap().parse().unwrap()
}
