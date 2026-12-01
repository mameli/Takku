---
name: meeting-prep
description: Use when the user wants to prepare for an upcoming meeting, a call with someone or a recurring sync, or wants a pre-meeting brief of open items with a person or project. Builds a brief from past meetings recorded with Takku.
---

# Preparing a meeting

Build a short brief from the user's past meetings, through the `takku` MCP tools (read only). Without them, use the `takku` command (`takku list --query NAME`, `takku search WORDS --sort date --from YYYY-MM-DD`, `takku get ID --no-transcript`; plain text is compact for browsing, and `--json` gives the same fields—never truncate `--json` blindly with `head -c`).

1. Find the past meetings that matter: `list_meetings` with the person's name, the team or the recurring title as `query` (participants and speakers are matched), and `search_meetings` with the project or topic using `sort: "date"` (by default `search_meetings` sorts by occurrences, not date). Look back about two months (`from`) unless the user says otherwise. Do not skip recent *Daily* or *Standup* matches just because the title is generic.
2. Read the latest three to five with `get_meeting` (summary first, `include_transcript: false`; the transcript only when a point is unclear).
3. Write the brief:
   - **Where things stand**: one or two lines.
   - **Open actions**: who owes what, from which meeting, and whether a later meeting closed it.
   - **Decisions already taken**, so they are not reopened by mistake.
   - **Open questions** and topics that came up without a conclusion.
   - **Suggested agenda** for the next meeting.
4. Cite each point with the meeting's date and title. Leave out what you cannot find instead of guessing.
