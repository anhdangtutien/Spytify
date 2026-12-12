# Taste
- Communicates in Vietnamese and expects replies/status summaries in Vietnamese. Confidence: 0.7
- Dislikes unnecessary user-facing toggles: if a feature can just work well by default at negligible cost, prefers removing the setting and making the behavior always-on instead of exposing a switch. Confidence: 0.6
- Expects automatic fallback chains that prefer data already present in the input (e.g. cover art embedded in the media file) over broader defaults (e.g. album-level art), with explicit user choices taking top priority; will correct implementations that invert this order. Confidence: 0.5
- Wants visual consistency across the UI: new icons/logos should inherit the same tone as comparable existing ones (theme grey + accent) instead of hardcoded colors like plain white. Confidence: 0.6
- Wants icons rendered as plain glyphs — no decorative chrome (no square border box, background frame, or circle badge around the icon). Confidence: 0.55
- Prioritizes unblocking core actions over data quality: image upload must always work (fallback to local/compressed data URL when the remote upload fails), with things like resolution normalization deferred to a later pass rather than blocking the user. Confidence: 0.6
- Expects real artwork fetched from the source (via backend/API) instead of synthetic placeholders — corrects screens that render gradient/initial-letter avatars or covers when the real image is obtainable. Confidence: 0.55
- Prefers list-style editors/forms: shared metadata (album, artist, cover) entered once, then each item appended one at a time via an explicit "add" button, ending with a single confirm/cancel — rather than a single bulk form. Confidence: 0.5
- Wants suggestion/recommendation surfaces personalized from the user's recent watch history, with topic-balanced seeds (one representative per category such as gaming, entertainment, vlog, gym, tech, science) for first-time users instead of a flat list of famous creators. Confidence: 0.5
