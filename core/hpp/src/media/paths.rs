//! Native media engines and recent FFmpeg builds use the local path suffix
//! when selecting a demuxer. Never leak upstream names, queries, or credentials.
//! The suffix is only a hint: the resource index and the session still own
//! all access, range, transform and version decisions.
pub(super) fn root(format: &str) -> &'static str {
    if cfg!(feature = "native-media-paths") && format == "hls" {
        ".m3u8"
    } else {
        ""
    }
}

const SEGMENTS: &[&str] = &[
    ".ts", ".m4s", ".mp4", ".m4a", ".aac", ".mp3", ".vtt", ".webvtt", ".ac3", ".ec3",
];

pub(super) fn child(kind: &str, path: &str, tag: bool, fragmented: bool) -> &'static str {
    if !cfg!(feature = "native-media-paths") {
        return "";
    }
    match kind {
        "playlist" => ".m3u8",
        "segment" => {
            let ext = path.rsplit_once('.').map(|(_, ext)| ext).unwrap_or("");
            SEGMENTS
                .iter()
                .copied()
                .find(|s| s[1..].eq_ignore_ascii_case(ext))
                .unwrap_or(if fragmented && tag {
                    ".mp4"
                } else if fragmented {
                    ".m4s"
                } else {
                    ".ts"
                })
        }
        _ => "",
    }
}

pub(super) fn index(path: &str) -> Option<usize> {
    let n = match path.split_once('.') {
        Some((n, _))
            if cfg!(feature = "native-media-paths")
                && (&path[n.len()..] == ".m3u8" || SEGMENTS.contains(&&path[n.len()..])) =>
        {
            n
        }
        Some(_) => return None,
        None => path,
    };
    if !n.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    n.parse().ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn hints_preserve_opaque_indices() {
        assert_eq!(index("31"), Some(31));
        for bad in [
            "",
            ".ts",
            "1.2",
            "2.mp4.bak",
            "3/4",
            "x.ts",
            "6?sig",
            "-7",
            "+8",
        ] {
            assert_eq!(index(bad), None);
        }
        if cfg!(feature = "native-media-paths") {
            assert_eq!(root("hls"), ".m3u8");
            assert_eq!(index("8.m3u8"), Some(8));
            assert_eq!(child("segment", "/a.AAC", false, false), ".aac");
            assert_eq!(child("segment", "/a", true, true), ".mp4");
            assert_eq!(child("segment", "/b", false, true), ".m4s");
            assert_eq!(child("segment", "/b.bin", false, false), ".ts");
            for ext in SEGMENTS {
                assert_eq!(index(&format!("42{ext}")), Some(42));
            }
        } else {
            assert_eq!(index("8.m3u8"), None);
            assert_eq!(child("segment", "/a.ts", false, false), "");
            assert_eq!(root("hls"), "");
        }
        assert_eq!(root("progressive"), "");
        assert_eq!(child("key", "/a.key", true, false), "");
    }
}
