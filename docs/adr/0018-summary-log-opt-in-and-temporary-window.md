# Summary log is opt-in on fresh installs and supports temporary activation

This ADR amends [ADR 0010](0010-summary-log.md) on the default state of the Summary log while keeping its format, location (`~/.takku/summary-log/`), 5 MB cap, and independence from audio retention unchanged.

## Context

ADR 0010 enabled the Summary log by default so users could immediately inspect requests and replies when tuning Templates. However, the Summary log stores full Meeting Transcripts, Personal notes, and replies in plain JSON outside the Vault, independent of audio retention. For a privacy-focused product, keeping an additional local copy of confidential Meeting text on disk without explicit consent is surprising for new users who never tune Templates.

## Decision

1. **Fresh installations** start with the Summary log turned **off** by default.
2. **Existing installations** keep their current choice: an explicit preference (`true` or `false`) is preserved, and an upgrade from an installation that predates the opt-in policy preserves the previous implicit `true` default and never deletes existing log files.
3. Users can enable the Summary log permanently or **temporarily** (for 24 hours) when debugging a Template, with automatic reversion to the previous state after the window ends—even across app restarts.
4. Turning the Summary log off (or letting a temporary window expire) stops writing new entries and never deletes existing entries.

## Consequences

- New users never accumulate unrequested plain-text copies of Meeting transcripts in `~/.takku/summary-log/`.
- Existing users upgrading Takku experience no surprise behavior change and lose no existing log files.
- Template authors can still enable logging permanently or for a bounded 24-hour debugging session right from Settings.
