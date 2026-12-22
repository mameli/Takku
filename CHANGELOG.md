# Changelog

What changes in each version of Takku, newest first. **Before you update** lists what needs your attention, when there is something. Downloads: [GitHub Releases](https://github.com/mameli/Takku/releases).

Takku was called Steno up to 0.2.1.

## 1.22.6 (2026-12-22)

- **Shared `TranscriptCore` 0.1.1**: extracted `AgentCLI`, `AgentCLIRunner`, `ChatClient`, `ExtraParameters`, `ProviderEndpoint`, `ReasoningEffort`, `Error.logCode`, `LogRedaction`, and `Vocabulary` into the shared `TranscriptCore` package while keeping Takku's batch defaults (`RetryPolicy.batch`, 15-minute agent timeout, and Mu's default retries for long meetings).
- **Localized `TranscriptCore` errors and labels**: mapped provider, agent CLI, and extra-parameter errors and Reasoning labels back to Takku's string catalog across all 5 languages (`en`, `it`, `de`, `fr`, `es`), including localized HTTP 402 handling for both Takku Credit (exhausted balance) and third-party providers.

## 1.22.5 (2026-12-22)

- **Mu (`mu-harness`) 0.1.9 integration**: new Mu profiles default to *Low* reasoning (preventing errors on models that reject `"none"`), Takku reads per-model `reasoning_efforts` from `mu models --json`, forwards `--timeout` while keeping Mu's default retries for long meetings, logs `cached_tokens` and the resolved/upstream `model`, forwards `done.finish_reason` so truncated summaries report an error instead of silently finishing, and simplifies the sign-in hint to `mu auth login <provider>`.
- **FluidAudio 0.18.8**: Cohere Transcribe 2.0 cross-attention cache (`v5`) and INT8 Nano decoder (existing `v3` downloads keep working via automatic fallback), lower alignment memory footprint, faster Parakeet Unified decoding with tail punctuation fixes, and fewer false custom-vocabulary insertions.
- **Sparkle 2.11.0**: security fixes for package-based updates, sandboxed update paths, and user-initiated links, plus app activation when checking for updates from the menu bar.
- **WhisperKit 1.2.0**: improved transcription accuracy with fewer silence hallucinations (`noSpeechProb`), fixes for dropped speech and clips ≤ 1 s, explicit error if every VAD chunk fails, capped Core ML prediction queue, and ~40% faster token sampling.

## 1.22.4 (2026-12-18)

- **Mu (`mu-harness`) provider support**: added Mu as a coding-agent CLI Provider in *Settings → Summary*, running hermetically with `--no-tools`, `--no-session`, `--no-config`, and `--jsonl`.
- **Complete Agent CLI logging**: Agent CLI profiles now pass their Reasoning level through to `ChatClient`, include `reasoning` in request logs, and record both `agent` and `reasoning` in the Summary log.

## 1.22.3 (2026-12-17)

- **Safer Regeneration, note saving, and cleanup**: *Regenerate Summary* never overwrites an existing Summary when *Transcript only* or a deleted Profile is selected; Meeting note updates are now atomic and conflict-aware (preserving symlinks, creation dates, and concurrent edits in Obsidian); automatic cleanup and *Delete audio* only remove recognized audio, caches, and Vault-verified copies of Transcripts and Screenshots.
- **Immediate Track warnings and smoother recording**: Takku now alerts immediately if a Track stops writing audio (distinct from silence) and offloads audio conversion, AAC encoding, and Segment rotation off the real-time capture callbacks.
- **Keep audio and expiry warnings**: individual Recordings can be excluded from automatic retention (*Keep audio*), and failed Recordings approaching expiration surface their expiry date and recovery options in the menu and Settings.
- **Faster menu, live Track status, and actionable errors**: recent meetings load from a background index without blocking menu opening, impossible actions are hidden, live Microphone and System audio status appear in the menu during recording, and errors open a full keyboard-accessible *Error Details* window with sanitized copyable details.
- **Cleaner Settings and shorter onboarding**: *Settings → Summary* now uses a compact profile list with a drill-in editor, collapsible *Advanced* and *Data & privacy* disclosures; *Storage & Privacy* calculates space and cleans audio asynchronously and adds a 24-hour temporary Summary log option (opt-in on fresh installs, preserving existing preferences); the welcome tour is shortened to 4 main steps with a real readiness summary while keeping the illustrated tour accessible anytime.

## 1.22.2 (2026-12-15)

- **All GitHub Copilot models shown**: Copilot's model menu now lists every picker-enabled chat model on your plan (including newer models such as Gemini 4 and GPT-6.2/6.3 that carry no policy object in Copilot's catalog) and hides deprecated models that are no longer in Copilot's picker.
- **Updated TensorX example and Takku Credit estimates**: the TensorX example Profile now uses `deepseek/deepseek-v4.1-flash-1214`, and the welcome window's Takku Credit pack estimates match the updated pricing (about 200 / 400 / 800 meetings).

## 1.22.1 (2026-12-12)

- **FluidAudio 0.18.7**: Cohere Transcribe 2.0 runs up to 5× faster with word timestamps, keeps memory flat across long Meetings and repeated processing, and uses updated 2.0 checkpoints that fix garbled output on some Apple Silicon Neural Engines (such as M2 Pro on macOS 15.6). Parakeet also recovers words that could be dropped at seams.

## 1.22.0 (2026-12-08)

- **Cohere Transcribe 2.0 Nano (recommended new default)**: local speech recognition via FluidAudio with 10 ms word timestamps and `.clean` mode (which drops stutters and repetitions automatically). It is slower than Parakeet Ultra (~1–1.5 min per hour of audio instead of ~30 s, still near-instant live), but noticeably more accurate — cleaner Italian grammar, technical terms and version numbers, no hallucinations on short replies, and sharper speaker handoffs. New installs start with it; if you are updating from an older Takku, your current model stays in use, so **open *Settings → Transcription* to download and switch to Cohere Transcribe 2.0 Nano (recommended)**. The full **Cohere Transcribe 2.0** model is also available under *Other models*. Cohere covers 9 of the 25 meeting languages (including Italian and English); Takku warns in Settings if a ticked language is not supported by the selected model.
- **Scriptable models and reprocessing in the CLI**: `takku models` lists available local transcription models (marking downloaded and active ones), `takku import --model ID|NAME` overrides the model for a single import without changing Settings, and `takku reprocess ID [--model ...] [--language ...] [--profile ...] [--from-scratch]` rebuilds a meeting's transcript from its recording.

## 1.21.2 (2026-12-01)

- **Find the latest update in one search**: `takku search` and the `search_meetings` MCP tool now accept `--from`/`--to` (`from`/`to`) date filters and `--sort date` (`sort: "date"`) to order matching meetings newest first instead of by occurrences. The `meeting-context` and `meeting-prep` skills were updated to use date sorting for status updates and not skip recent recurring standups or dailies.

## 1.21.1 (2026-11-24)

- **Clean summaries without stray backticks**: some models (such as Antigravity's Gemini) wrap the transcript timestamps they cite in backticks (`` `[12:34]` ``), which left empty `` `` `` pairs at the end of bullets when Takku stripped the times. Takku now removes backtick-wrapped timestamps too, keeping normal inline code untouched.

## 1.21.0 (2026-11-24)

- **Antigravity writes the Summary**: + in *Settings → Summary* → **Antigravity** uses the Google plan you signed in to with Google's `agy` command, like the other coding agents: no API key, no tools, none of your Antigravity setup, and nothing of the meeting left in `~/.gemini`. Pick a model (Gemini 4 Neon, Gemini 3.8 Flash…) and how much it reasons; a new Profile uses Antigravity's default model at *Low*.
- **Agent models open ready**: a coding agent's Model menu remembers the last list read from its CLI and refreshes it in the background while checking the CLI in parallel, showing a spinner only the first time.
- **Whole videos imported**: some MP4 files, such as videos merged by yt-dlp, were imported only in part (the first 2 or 3 minutes of a 19-minute video) with no error, because macOS's audio file reader saw only their start. Takku now notices when that reader sees less than the file's audio track and reads the whole track another way.
- **FluidAudio 0.18.4**: Parakeet keeps the full stop at the end of a stretch that ends in a pause, a model download that left a broken file is downloaded again instead of failing to load, and speaker recognition uses less memory on long meetings.

## 1.20.1 (2026-11-13)

- **A pasted API key just works**: in *Settings → Summary*, pressing *Test connection* or *Use for Summaries* right after pasting a key saves it to the Keychain first, trimming stray spaces and line breaks. Before, the test ran without the new key unless you pressed Return or *Save key*.
- **Clearer names in the menu**: the Summary Profile that writes no summary is now called *Transcript only*. `takku import --profile` accepts both `transcript` and `"Transcript only"`.
- **A shorter welcome tour**: each tour page has *Skip to setup*, which goes straight to the permissions, the transcription model and who writes the Summary. The model keeps downloading meanwhile.
- **Shorter, plainer texts**: each coding agent's Profile now says in two lines whose plan it uses and that it runs with no tools, session or settings. Errors about a deleted Profile, a changed address or used-up Takku Credit point to *Settings → Summary* and *Regenerate Summary*, the names you see in the app. The Italian translation now says *Trascrizione*, *Riepilogo* and *riunione* everywhere.

## 1.20.0 (2026-11-13)

- **More transcription models, the best ones first**: *Settings → Transcription* now offers four models first: Parakeet Ultra (recommended, the most accurate), Whisper Large v3 Turbo (always in the meeting language), the new **Parakeet Redux** (the lightest, about 220 MB) and the new **Phonon-2** (English only, the fastest). *Other models* opens every other model Takku can use: Whisper from Tiny to Large v3, Parakeet v3, Phonon-2.5, and Bark 3.0 for English, word for word or without fillers. If you pick an English-only model with another meeting language ticked, Takku tells you meetings in that language would come out wrong.
- **Fewer missing words**: Parakeet now catches words that fell between two stretches of audio, and the first words of a long recording. A model download that gets interrupted picks up where it stopped instead of starting over.
- **Claude Fable 5.2**: a Claude Code Summary Profile now lists Anthropic's newest model.

## 1.19.5 (2026-11-11)

- **What to do next, where you are**: "Summary ready" now says how many speakers have no name and offers *Name speakers…*; "Processing failed" offers *Regenerate Summary*, to click once the Profile is fixed. The menu shows your last meeting with its actions on the first level, so naming the speakers or regenerating no longer means three submenus down. The *Recognise voices* setting says where you name the speakers.
- **No more inactive Profiles to start with**: a new Mac no longer finds Ollama, Mistral, TensorX, OpenRouter and Takku Credit in the Summary list, unused. You start with the one you choose in the welcome window; the others are in the + menu, added when you pick them.
- **Your coding agent in one click**: if Codex, Claude Code or GitHub Copilot is installed and signed in on your Mac, the welcome window's Summary step finds it and offers *Use <agent>*: the Summaries go through the plan you already pay for, with nothing to set up. A GitHub Copilot Profile now also says when Copilot is not signed in, before the first Summary fails.
- **Errors that say what to do**: a Summary Profile for a server on your Mac that is not running no longer says only "Could not connect to the server". It says nothing answers at its address, that Takku does not install it, and what to open: Ollama (from ollama.com) on its usual port, LM Studio's server, or llama.cpp. An agent CLI that fails now shows its own error instead of the hint to `--help` printed after it, and when it does not know an option Takku uses, it tells you to update it and Takku.

## 1.19.4 (2026-11-11)

- **Notifications you turned off can be found again**: macOS asks only once whether Takku may show notifications, so after *Don't Allow* nothing told you why "Summary ready", the call suggestions and the warnings while recording never came. Now *Settings → General* says so and opens Takku's page in System Settings → Notifications. A new Mac is asked in the welcome window, with the microphone and the system audio, instead of at the first launch before anything is explained.

## 1.19.3 (2026-11-11)

- **A busy provider no longer costs you the summary**: when your Summary Profile answers that it is overloaded (429, 5xx) or the connection drops, Takku asks again after 5 and then 20 seconds, waiting longer if the provider asks for it. In a long meeting summarised in blocks, one block that fails no longer throws away the ones already written. A wrong key, no credit or a timeout still fail right away.
- **Less memory at the end of a long meeting**: the Segments are transcribed one after the other instead of all being decoded at once, so a Reprocess or an import of hours of audio no longer fills the memory.
- **A faster notes folder**: Takku finds a meeting's note by reading only the top of each file, not the whole file.

## 1.19.2 (2026-11-06)

- **What a meeting says stays text in your note**: a summary is written from what other people said, and an import can carry a video's description, so neither can now make Obsidian do anything by itself. Remote images become links, HTML is shown as text (except a few plain tags such as `<br>` and `<b>`) and Dataview blocks and inline queries do not run. The images of your notes folder, such as Screenshots, stay as they are.
- **The summary stays in its place**: a reply with a code block left open, or with carriage returns, could push the rest of the note out of the part Takku manages. Now the whole reply stays inside it, and a participant or speaker name with a line break in it stays on one line.
- **Files that stopped Takku**: an audio file whose header says 0 Hz is refused as an unsupported format, and a time too large in a Transcript or a Screenshot name edited by hand is read as text. Neither stops Takku any more.
- **A lighter Vocabulary in the summary**: the prompt carries only the first three variants of a term, since the transcript the model reads has them all replaced, also when a summary is regenerated from your notes folder. A passage that makes no sense is left out, with no bullet saying it is unclear.
- **Your key goes only to the address you see**: if you edit a Profile's address after a meeting started, its key is no longer sent to the old one: the note says so, and *Retry* uses the new address.
- **Less in a problem report**: the logs no longer quote the text of errors, and any address or path left in them is hidden when the file is written. *Report a problem…* is now only in *Settings → About*, no longer in the menu.
- **`~/.takku` is for your account alone**: the Summary log holds the whole text of your meetings, and another account on the Mac could read it.
- **Codex runs with web search off**, like every other tool, and the import skill keeps what a video says out of the shell commands it writes.

**Before you update**: a Template that asks the model for HTML, remote images or Dataview blocks now gets them as plain text or links.

## 1.19.1 (2026-11-05)

- **Titles that cost less credit**: the title of a meeting used to send the whole summary to your Summary Profile just to get six words back. Now Apple Intelligence on your Mac writes it first, free and without anything leaving the Mac, and your Profile only does it if the Mac cannot. When it does, it reads the start of the summary, not all of it, so the title costs a fraction of what it did.

## 1.19.0 (2026-11-04)

- **Summaries with the coding agent you already pay for**: + in *Settings → Summary* adds **Codex**, **GitHub Copilot**, **Claude Code**, **OpenCode** or **Pi** as a Summary Profile. Takku runs the CLI you installed and signed in to, so the summary uses your plan and there is no key to paste. Each run has no tools and none of your coding setup, and keeps no session: a sentence said in a meeting cannot make the agent run a command or read a file. The profile says when the CLI is missing or signed out and what to run in Terminal, and its menu lists the models your agent offers. Claude Code at your own risk: [README → First setup](README.md#first-setup).
- **Where the text goes is your choice**: the line under the Summary Profiles no longer speaks only of OpenAI-compatible servers.

## 1.18.1 (2026-11-04)

- **Context and language for an import**: `takku import --notes "Video by Theo"` puts a line in the note's personal notes, which the summary reads, so it knows who speaks or which course a lecture belongs to (with yt-dlp, the video's channel and description: [README → Your meetings in the terminal](README.md#your-meetings-in-the-terminal)). `--language de` transcribes a file in a language you have not ticked in Settings, without changing them for your meetings.
- **Skills for your AI assistant**: besides finding what was said and preparing a meeting, the Takku skills now import a recording or a YouTube video for you and help you write Templates, and they use the `takku` command when the MCP server is not set up. Claude Code gets them as a plugin (`claude plugin marketplace add mameli/Takku`, then `claude plugin install takku@takku`), any other agent with `npx skills@latest add mameli/Takku`: [README → Your meetings in an AI assistant](README.md#your-meetings-in-an-ai-assistant-mcp).

## 1.18.0 (2026-11-04)

- **Import from the terminal**: `takku import FILE…` makes audio or video files meetings, as *Import audio…* does, with the Template, Summary Profile, title and folder you give it (`--template`, `--profile`, `--title`, `--folder`). It opens Takku if needed, waits for each note and prints its path, or the note and its summary with `--json`. With yt-dlp, a YouTube video becomes a summary in one command: [README → Your meetings in the terminal](README.md#your-meetings-in-the-terminal).
- **Imports in a folder of their own**: a lecture or a video no longer has to end up in `Meetings/`. `takku import --folder Lectures/Law` puts the note anywhere in your notes folder, with its transcript in a `Transcripts` folder next to it; a Template can do the same with `folder: YouTube` in its frontmatter, also for *Import audio…* from the menu. Meetings you record stay in `Meetings/`. On a new install, Lecture and Full text come with `folder: Lectures`, and a new **Video** Template (talks, tutorials, podcasts: main points, topics with their start time, what the video mentions, no sponsors) with `folder: Videos`; Templates you already have are left as they are.
- **More from the terminal**: `takku regenerate ID` writes a new summary, with the meeting's own Template and Profile or others you give it; `takku templates`, `takku profiles` and `takku status` show the Templates, the Summary Profiles and what Takku is recording or processing. `takku get --json` now has the summary alone, in `summary`.
- **The MCP server sees more, still read only**: an assistant can list your Templates and Summary Profiles (never their addresses or keys) and see whether a meeting is still being processed. It still cannot import or change anything.

## 1.17.0 (2026-11-03)

- **A meeting left recording stops by itself**: Takku had no limit, and a meeting forgotten after the call kept recording for days. Now, after 15 minutes with nobody speaking, Takku stops it and writes the note; and from the second hour of a meeting a notification reminds you every hour that it is still recording, with a button to stop it.
- **Takku updates itself**: when a new version is out, *Takku … is available…* in the menu (or *Install…* in Settings → About) shows what is new and *Install Update*: Takku downloads it, replaces itself and opens again, never in the middle of a meeting. *Check Now* in Settings → About looks right away. Updating from 1.16.1 or earlier still takes the steps at [takku.app/update](https://takku.app/update), once.

## 1.16.1 (2026-11-03)

- **Meeting languages from your Mac**: on a new install the languages ticked are your Mac's (those Takku transcribes) and English, instead of always Italian and English; the welcome window shows them on the *Transcription* page, to tick the others your meetings are in. A Takku already set up keeps its languages, with your Mac's added.
- **A meeting in a language not ticked is no longer lost**: with Parakeet, sentences in a language not ticked were all left out, and a meeting in that language came out empty. When a whole part of the meeting is in one such language, Takku now keeps it, and the menu and the notification say which language to tick in *Settings → Transcription*. A meeting already processed empty comes back with *Reprocess Recording…* → *Transcribe again from scratch*.
- **Settings → About**: the version, *Check for updates* (moved from *General*), the new version to download when there is one, the welcome tour to see again, the website, what's new and *Report a problem…*.
- **Updating, step by step**: *Takku … is available…* in the menu now opens [takku.app/update](https://takku.app/update), with the steps in plain words, instead of this GitHub page.

## 1.16.0 (2026-11-02)

- **Your meetings in the terminal**: `takku list`, `takku search` and `takku get` print your meetings, the ones containing some words with the matching lines, or a note with its Transcript, without starting the app; `--json` gives the same fields as the MCP server, for scripts. Homebrew now installs the `takku` command with the app: [README → Your meetings in the terminal](README.md#your-meetings-in-the-terminal).
- **Takku plugin for Codex**: `codex plugin marketplace add mameli/Takku`, then `codex plugin add takku@takku`, gives Codex the MCP server and two skills, to find what was said in your meetings and to prepare a brief for the next one: [README → Your meetings in an AI assistant](README.md#your-meetings-in-an-ai-assistant-mcp).

## 1.15.2 (2026-11-02)

- **Takku in German, French and Spanish**: menus, Settings and the welcome window follow the language of your Mac. Whisper's stock sentences in these languages (*Vielen Dank*, *Merci d'avoir regardé*, *Muchas gracias*…) are dropped from the Transcript when they stand on a short burst of sound, like the Italian and English ones.
- **Shorter texts** in Settings and in the welcome window, and a shorter README.

## 1.15.1 (2026-11-01)

- **Stop processing**: a Meeting being processed or waiting in the queue can be stopped from the menu (*Stop processing* under the current one, or in its *Recent meetings* submenu). A Regenerate or a Reprocess you stop leaves the Meeting as it was, Summary and Transcript included; a Meeting stopped at its first Processing keeps its audio for *Reprocess Recording…*.
- **A provider that does not answer no longer holds the queue for half an hour**: a request to an external model now fails after 10 minutes without an answer, or 15 in all, instead of 15 and 30 (a model on your Mac keeps the long limits; a long Summary in blocks gets these limits for each request). The menu shows how long the current step has lasted, from the first minute (*Writing Summary · 4 min*).

## 1.15.0 (2026-11-01)

- **Summaries with Apple Intelligence**: on a Mac with Apple Intelligence (macOS 26 or later), *Use Apple Intelligence* in the welcome window, or + → *Apple Intelligence* in *Settings → Summary*, writes the Summaries on the Mac: free, nothing to set up, and nothing leaves the Mac. Its model is small, so an hour-long meeting takes a few minutes and the Summary is shorter and less precise than with a large model.
- **A title even without a Summary**: with *Transcript* as Profile, on a Mac with Apple Intelligence, the note is renamed with a short title written on the Mac from the start of the Transcript, instead of staying *Meeting*.
- **Takku Credit: meetings per pack recalculated**: the welcome window and takku.app said about 400, 800 and 1,600 meetings for the 5, 10 and 20 € packs, a count that no longer matched the price of a Summary. They now say about 120, 240 and 480, counting meetings of about 30 minutes: a 30-minute meeting costs about 3 cents, an hour about 5. The price of the packs and the credit already bought do not change.

## 1.14.0 (2026-11-01)

- **Your meetings in Claude and other assistants**: `Takku mcp` serves the notes folder over MCP, read only, so Claude Code, Claude Desktop or another assistant can list your meetings, search what was said and read a note with its Transcript. One line sets it up: [README → Your meetings in an AI assistant](README.md#your-meetings-in-an-ai-assistant-mcp).
- **Less of the others' voice in your lines, more of yours kept**: with the call on the speakers, the microphone also hears the others. Takku now compares the loudness of the microphone and of the system audio every 20 ms: what is only the others coming back from the speakers is removed even when the words came out different, and what you say over them stays even when it repeats their words. With headphones nothing of yours is removed. Words spelled a little differently (*riunione*, *riunioni*) now count as the same when the signal cannot tell.
- **No more made-up sentences on noise**: a click, a cough or the hum of the room could become a sentence in the Transcript. A small speech detector (Silero, a few MB, downloaded the first time) now checks that someone spoke where a sentence was recognised. *Reprocess Recording…* applies both to a meeting still on your Mac.
- **Calls suggested sooner, and only calls**: a call in Zoom, Teams, FaceTime, Slack, Webex, Discord or Skype is suggested after about 5 seconds instead of 15; a browser (Meet, Teams on the web) or WhatsApp, Telegram and Signal stay at 15, since there it could be a voice message. Any other app using the microphone, a dictation app for instance, no longer gets a suggestion. Zoom's and Firefox's calls are named after the app instead of a helper process, an app back on the microphone within a minute (reconnecting, a mute) is not suggested again, and waking the Mac no longer counts the sleep as time on the microphone.

## 1.13.0 (2026-11-01)

- **A new welcome window**: a short tour, drawn on squared paper, shows what Takku does before asking for anything: it records the call, marks a moment and keeps a slide with a shortcut (try them while the tour plays), names the speakers and works beyond calls, for a lecture or an imported memo. Then the setup, one page at a time: where the notes go, the permissions, the transcription model (already downloading during the tour) and who writes the Summary.
- **Permissions as they really are**: one button for the microphone and the system audio, which Takku checks with a short test sound, since macOS does not say whether the system audio is allowed. For screenshots, *Allow…* opens System Settings with Takku ready to drag into the list; after the reopen macOS asks for, the welcome window comes back where you left it.
- **No Obsidian needed**: Takku writes plain Markdown into a **notes folder**, any folder. The welcome window offers *Use Documents/Takku*, or choose your own folder, your Obsidian vault too. Without Obsidian, the notes open in the Mac's app for Markdown. Settings, menus and messages now say *notes folder* instead of *Vault*.
- **Takku Credit from the welcome window**: choose who writes the Summary, a model on your Mac or an external one. *Use Takku Credit…* shows the packs; once you buy one, paste the key from the email and *Activate*: the Summary Profile is ready, with nothing to set up in Settings. *I already have a key* skips the packs.
- **Templates for lectures**: a new install gets *Lecture* (study notes) and *Full text* (the whole lecture rewritten, formerly the *Sbobina* example) next to *Notes*. An existing Templates folder is left as it is: copy them from [`examples/templates`](https://github.com/mameli/Takku/tree/main/examples/templates) if you want them.
- **Keyboard shortcuts in a sheet**: *Settings → General → Keyboard shortcuts → Change…*, so the three shortcuts no longer take a whole section.

## 1.12.0 (2026-10-30)

- **Recent meetings, clearer actions**: *Retry* is replaced by *Regenerate Summary*, which always writes the Summary again from the Transcript in your Vault (your corrections included, even while the audio is still there), and *Reprocess Recording…*, which rebuilds the Transcript from the audio after asking, because it replaces the edits you made to it. It reuses what was already transcribed when still valid, so a new Vocabulary word or Speaker name is applied in seconds; tick *Transcribe again from scratch* to redo it all, voices included. The notification says which of the two happened. *Open Transcript* opens it directly, and a failed meeting shows its error in its own submenu.
- **Name speakers**: *Recent meetings → Name speakers…* opens a small window with a field for each Speaker of the Transcript and the calendar's invited participants as suggestions. To tell who is who, each Speaker shows the first words of what they say and, while the audio is kept, ▶ plays a few seconds of their voice; press it again for another passage. *Save and Regenerate* writes the names in the note and a new Summary. Editing `speakers` in the frontmatter still works.
- **Recognises voices you have named** (off by default, *Settings → Transcription → Recognise voices*): when you name the Speakers, Takku remembers their voices on your Mac and, in the next meetings, fills in the name of a voice it recognises in *Name speakers…*, marked *Recognised by voice* for you to check before saving. Voices are only computed while the audio is kept. A voice is biometric data, so turn it on only for people who agreed; Settings lists the voices remembered and forgets one or all. The first time it downloads a model of about 22 MB.
- **What Takku is doing**: while it works, the menu shows the meeting and its phase: transcribing (part N of M), identifying speakers, writing the Summary (part N of M on a long meeting), merging it. Importing several files shows which one is being converted.
- **Your own keyboard shortcuts**: *Settings → General → Keyboard shortcuts* changes or removes the shortcuts to start or stop a meeting, mark a moment and take a screenshot (by default still ⌃⌥⌘R, ⌃⌥⌘M and ⌃⌥⌘S). Useful when another app already uses one. The menu shows the shortcuts in use on the right.
- **Screenshots of the active window**: ⌃⌥⌘S takes only the window you are looking at, not the whole screen with the menu bar and everything else open. A window in full screen, like a shared presentation, is taken whole.
- **Templates for Holacracy meetings**: [`Tactical`](examples/templates/Tactical.md) and [`Governance`](examples/templates/Governance.md) in `examples/templates`, to copy into `~/.takku/templates/`. Complete minutes in the meeting's language: every tension or proposal with its discussion, every action as a checklist, adopted texts as close to verbatim as possible.
- **The note no longer opens by itself** when a meeting starts, so Obsidian does not jump in front of the call. Open it with *Open note* in the menu while recording, or turn on *Settings → Notes → Open the note when a meeting starts* to have it as before.
- **A failed attempt no longer erases a good Summary**: if *Regenerate Summary* or *Reprocess Recording…* fails (no internet, provider error), the previous Summary and Transcript stay in the Vault; the error is in the menu and in the notification.
- **Imported files**: the note says the recording is queued instead of *Recording in progress*; an old memo imported now appears first in *Recent meetings*, and its audio is kept for the full period from the import, not from when it was recorded. If parts of the file could not be read, the notification says which seconds were skipped.
- **Safer with your data**: if Obsidian Sync leaves two copies of a note or Transcript with the same ID, Takku tells you which files instead of updating one at random. Without a Vault the Transcript is never deleted with the audio, since it is the only copy, and the notification opens it. A damaged Recording folder is reported once and its audio kept, never cleaned up. The daily cleanup no longer reads every Transcript in your Vault for every past meeting. A screenshot taken just before *Stop* is no longer lost.

## 1.11.1 (2026-10-27)

- **Takku's icon in Mission Control**: while Settings or the welcome window is open, Takku shows up like any other app, with its icon in the Dock, in ⌘-Tab and under its window in Mission Control (useful with *Group windows by application* on). When you close the window it goes back to the menu bar only.

## 1.11.0 (2026-10-27)

- **Better at telling the voices apart**: Takku now uses NVIDIA's Nemotron 3 Diarization, free and on your Mac like the previous one. On real meetings it no longer splits one person into two Speakers, keeps apart someone who speaks rarely, and gives a Speaker to short replies that used to stay as *Others*. Up to 8 voices per meeting. The model is about 190 MB, downloaded once at the first meeting with other people; the previous one is deleted. *Retry* on a meeting that still has its audio tells its voices apart again.
- **Import audio** no longer gives up on a video whose sound macOS cannot read in a few points (seen on files exported with ffmpeg): it reads the rest and leaves a short silence where it could not.

## 1.10.0 (2026-10-25)

- **Import audio**: *Import audio…* in the menu turns a recording made elsewhere into a meeting, without recording it again: a voice memo from your iPhone, a lecture, an in-person meeting, a call recorded by another app. Any audio format macOS reads works (m4a, mp3, wav…), and videos too (mp4, mov: only the sound is used), several files at once. Takku transcribes it on your Mac, tells the voices apart and writes the Summary as for a call. The note takes the date and time the file was recorded, and the calendar event of that moment. The file itself is left where it is.
- **Full text instead of a summary**: a Template with `full_text: true` in its header gets the whole meeting rewritten, cleaned up but complete, for example the full text of a lecture to study from. Takku writes it ten minutes at a time and joins the parts, so the end of a long lecture is as detailed as the beginning.
- **Parakeet Ultra is the default transcription model** for new installs: the most accurate, and fast. If you never chose a model, you keep Large v3 Turbo, already on your Mac; to switch, *Settings → Transcription*.
- **Tidier Settings**: one tab per subject (General, Notes, Transcription, Summary, Recordings) instead of one long page, and the actions of each row in a ⋯ menu instead of a row of buttons. Models still to download have a download icon, and how long the audio is kept is a menu of days, with *Forever* too.
- **Templates for lectures**: two examples to copy into `~/.takku/templates/`: [Lecture](https://github.com/mameli/Takku/blob/v1.10.0/examples/templates/Lecture.md) for study notes and [Sbobina](https://github.com/mameli/Takku/blob/v1.10.0/examples/templates/Sbobina.md) for the full text of a lecture.

## 1.9.0 (2026-10-24)

- **Takku Credit**: summaries with nothing to set up. Buy a pack at [takku.app/credit](https://takku.app/credit), paste the key from the email into the *Takku Credit* profile in *Settings → Summary Profiles*, then press *Use for Summaries*. The profile shows how much credit is left, and *Add credit…* buys another pack for the same key. It's optional and prepaid, with a model hosted in the EU: Takku stays free and works with any provider you choose. A new install finds it first among the ready-made profiles; if you already have profiles, press *Add Takku Credit*.

## 1.8.1 (2026-10-23)

- **Disk image**: Takku now comes as a `.dmg` instead of a zip. Open it and drag Takku into Applications. With Homebrew nothing changes.
- **Ready-made Summary Profiles**: a new install finds four in *Settings → Summary Profiles*: Ollama (Gemma 4 E4B on your Mac), Mistral, TensorX and OpenRouter. The remote ones only need your API key; then press *Use for Summaries*. If you already have Profiles, nothing changes.
- **Retry** of a failed Meeting keeps the Template it had, instead of the one shown in the menu (which goes back to the default at every stop): after a Provider error you get the same Summary you were waiting for.

## 1.8.0 (2026-10-21)

- **Screenshots** ([#4](https://github.com/mameli/Takku/issues/4)): while recording, ⌃⌥⌘S (or *Take a screenshot* in the menu) takes a picture of the screen you are looking at and marks the moment, like ⌃⌥⌘M. The pictures go into `Meetings/Screenshots/` in your vault and show up in the Transcript, under what was being said, and in the Summary, under the point they belong to (those that belong to no point are listed after it). They never leave your Mac: the model writing the Summary does not see them.

**Before you update**: the first ⌃⌥⌘S asks for the Screen Recording permission (new users get it as the last, optional step of the welcome window). macOS applies it once you reopen Takku, so give it after a meeting, not during one.

## 1.7.0 (2026-10-21)

- **Parakeet Ultra**: a new transcription model in *Settings → Transcription*. It is Parakeet v3 trained further by moondream: same 25 languages, same speed, fewer mistakes (on FLEURS, 24 languages, the error rate goes from 14.8% to 11.7% on average, and it is better than v3 in each of them). About 630 MB to download. Like v3, on short replies it can switch language.
- **Fewer made-up sentences with Parakeet**: on faint audio Parakeet, Ultra especially, can write sentences in a language nobody spoke (Slovak, German, Russian…). They are now dropped when they are clearly not in one of the Meeting languages ticked in *Settings → Transcription*: with only Italian ticked, English sentences are dropped too. Meetings already transcribed keep what they had.
- A word Parakeet could not recognise is written `[?]` in the Transcript, instead of an `<unk>` that Obsidian hid.
- Speakers are told apart better on short turns, with FluidAudio 0.17.7.
- WhisperKit 1.1.1: crash fixes and more robust model downloads.

## 1.6.0 (2026-10-21)

- **Open the notes in another editor**: *Settings → Obsidian Vault → Editor* chooses the app that opens the meeting notes and Transcripts, such as Zed or VS Code. Obsidian stays the default and the notes do not change. With another editor, *Recent meetings* opens the whole vault in it (or in the Finder, for editors that do not open folders). Turn on the editor's autosave: Takku reads your Personal notes from disk. More in the [README](https://github.com/mameli/Takku#using-another-editor).
- **Fix: your voice almost silent in the call while Takku records** ([#3](https://github.com/mameli/Takku/issues/3)). Takku's echo cancellation took over the built-in microphone: Teams and the other apps got almost nothing from it, until you quit Takku. Takku no longer uses it, and the others' voice the microphone picks up from the speakers is still removed from the Transcript.

## 1.5.1 (2026-10-20)

- **Better Summaries**, from the Summary log of 29 real meetings:
  - Actions are only what someone took on in the meeting, no longer every update of a stand-up, and with none there is no "No actions agreed" line.
  - Who does what comes from the Transcript only: names in the Personal notes or in the invitation, and voices Takku could not tell apart (*Others*), no longer get actions that are not theirs.
  - A variant listed in the Vocabulary always becomes its term in the Summary, and terms nobody said no longer turn up.
  - An email or a list of people pasted in the Personal notes is read as context, not as what was decided in the meeting.
  - Unnamed participants no longer appear as "Speaker N" in the bullets, and misheard figures or dates are left out instead of copied.
  - The default *Notes* Template groups a stand-up by project, writes its headings in the Summary language and leaves out *Next steps* when there are none. **Your `Notes.md` is not changed**: to get the new one, move it to the Trash and restart Takku.
- **Fix: *Use the calendar* turned itself off after an update.** When Takku found no access to the calendars it switched the setting off for good; now the switch only shows off until access is back, and the setting stays as you left it.

## 1.5.0 (2026-10-20)

- **Summary log**: Takku keeps a copy of every request it sends the model for a Summary, and of every reply, in `~/.takku/summary-log/`: one JSON file per Summary, Retry included, also when it fails. Use it to improve your Templates: write what was wrong in the `comment` field at the top of a file, then give a few files to a model you trust and ask what to change. Up to 5 MB, the oldest go first. It is on by default; turn it off, see how much it takes or delete it in *Settings → Recordings*. Takku never reads it, and *Report a problem…* never includes it.

## 1.4.1 (2026-10-20)

- **Fix: notes named after the wrong calendar event.** A meeting started a few minutes before the next call, or at the same time as other calls, could take the other event's name and participants. Takku still picks an event at the start, and while recording the menu now has *Calendar event*: every event in progress at the start, with its time, and *None*. Picking another one gives the note its name and participants; with *None* the Summary gives the title.
- Distribution lists invited to an event are no longer written in `participants`, like rooms and resources.

## 1.4.0 (2026-10-19)

- **Reasoning per Profile**: each Summary Profile can set how much the model reasons before answering: *Model default*, *Off*, *Low*, *Medium* or *High*. OpenRouter gets it in its own format and adapts it to each model; every other provider gets OpenAI's `reasoning_effort`, which not every model accepts.
- **Extra parameters**: a JSON field in the Profile for what a model needs beyond that, added to every request as written. For example `{"chat_template_kwargs": {"thinking": true}}` makes DeepSeek V4 reason on TensorX. The [README](README.md) has more examples; the provider's documentation says what to write.
- When the provider refuses a request, the error says what the Profile sets (reasoning, Extra parameters), and a long message from the provider is cut so that it stays readable in the notification and in the note.
- Replies from models that reason are read without their reasoning: Mistral's reasoning blocks and text between `<think>` tags no longer reach the Summary.
- **Faster Retry**: while the audio is there, a Retry no longer decodes the microphone audio or tells the Speakers apart again. On a 37-minute meeting the Summary request now starts after a fraction of a second instead of about 14. Thanks to [@tmnd1991](https://github.com/tmnd1991) ([#2](https://github.com/mameli/Takku/pull/2)).
- Processing logs every step with its timing, and *Report a problem…* includes them. They never contain the provider's address, only whether it is on this Mac or remote.
- **Hooks**: an example that writes the Summary with Copilot CLI, from your own subscription, for meetings recorded with *Transcript* only. See the [README](README.md).

## 1.3.2 (2026-10-15)

- The *buy me a coffee* link moves from the top of Settings to a grey note at the bottom.

## 1.3.1 (2026-10-15)

- **Buy me a coffee**: a link under the version in Settings, for anyone who wants to support Takku.

## 1.3.0 (2026-10-14)

### Removed: Steno support

Up to 1.2.0 Takku brought over what Steno had left on the Mac and read the notes Steno wrote. It no longer does either. If you never used Steno, nothing changes for you.

**Before you update**

- **Steno's settings, Recordings, models and API keys are no longer moved to Takku.** If Steno is still installed, open Takku 1.2.0 once before updating: it moves everything. Otherwise set Takku up again: choose the vault, add your Summary Profiles with their API keys, and download the transcription model. Steno's data folder, `~/Library/Application Support/Steno`, can then be deleted.
- **Notes written by Steno are no longer recognised.** A note or Transcript with `steno_id` in its frontmatter, or a summary between `%% steno:start %%` and `%% steno:end %%`, is no longer a Takku meeting: *Retry* cannot find it, it is missing from *Recent meetings → Show all in Obsidian…*, and the Hook is never run on it. Notes that Takku has rewritten at least once (after a Retry) already use `takku_id` and are fine.

  To convert the others, run this in your vault folder. It changes only the `steno_id:` lines and the two markers, in the files that have them. Back up the vault first, or commit it if it is a git repository.

  ```sh
  grep -rl --null --include='*.md' -e '^steno_id:' -e '^%% steno:' . | xargs -0 sed -i '' -e 's/^steno_id:/takku_id:/' -e 's/^%% steno:start %%$/%% takku:start %%/' -e 's/^%% steno:end %%$/%% takku:end %%/'
  ```

## 1.2.0 (2026-10-14)

- **Hook**: an executable at `~/.takku/hooks/after-processing` runs when each meeting is ready, and again after every successful Retry, with the paths of the meeting note and of the Transcript. Send meetings to Notion, Confluence, git or anywhere else. Guide and a ready-made Notion hook: [takku.app/hooks](https://takku.app/hooks).

## 1.1.0 (2026-10-13)

- **Templates and Vocabulary live in `~/.takku/`**, outside the vault and the same whatever the vault: `~/.takku/templates/` and `~/.takku/vocabulary.md`.
- Edit them from Settings with *Edit With*: a menu of the text editors on your Mac, your default one first. The Vocabulary row shows how many terms Takku read.
- Participants from the calendar are written readably: `ROSSI, MARIO` and `mario.rossi@…` become `Mario Rossi`.

**Before you update**

- Your Templates and Vocabulary are **not moved automatically**. Move them, or Takku uses its default Template and an empty Vocabulary:
  ```sh
  mkdir -p ~/.takku/templates
  mv <vault>/Meetings/_Templates/*.md ~/.takku/templates/
  mv <vault>/Meetings/_Vocabulary.md ~/.takku/vocabulary.md
  ```

## 1.0.1 (2026-10-11)

- The welcome window comes back in front after the microphone and system audio prompts.
- *Add a Profile in Settings…* opens Settings on the Summary Profiles, with a new Profile ready to fill in.
- **Call suggestions are off by default.** Turn on *Suggest recording when a call starts* in *Settings → General* to get them.

## 1.0.0 (2026-10-11)

- **Signed with an Apple Developer ID and notarized by Apple**: Takku opens like any other app, with no more *Open Anyway*.
- **Welcome window** at the first launch: permissions, vault, transcription model, summary and Open at login, step by step. *Set up Takku…* in the menu opens it again until a vault is chosen.

**Before you update**

- macOS treats the newly signed app as a new app once: it asks again for the microphone, the system audio and the calendars, and for your password to let Takku read the API keys you saved (choose *Always Allow*). Turn *Open at login* on again if you used it.

## 0.3.1 (2026-10-10)

- **Report a problem…** in the menu writes a report with Takku's version, your Mac, the models and the logs of the last 3 days, and opens a bug report on GitHub with those fields filled in. Nothing is sent by itself.

## 0.3.0 (2026-10-09)

- **Steno is now Takku**, from *taccuino*, the notebook in its icon. New app, bundle `app.takku.takku`, Homebrew cask `mameli/takku/takku` (`brew upgrade` replaces Steno with Takku). At the first launch Takku brought over Steno's settings, Profiles, Recordings, models and API keys.

**Before you update**

- The permissions (microphone, system audio, calendars, notifications) and *Open at login* must be granted again: macOS ties them to the app.

## 0.2.1 (2026-10-09)

- The ⭐ of a moment marked with ⌃⌥⌘M no longer shows up in the Summary.

## 0.2.0 (2026-10-09)

- **Calendar** (optional, *Settings → General*): a meeting started during an event gets a note named after it, with the invited people in `participants`, which help the Summary name the Speakers.
- **Speaker names**: write `speakers: - Speaker 1 = Mario Rossi` in the note's frontmatter and Retry: the Transcript shows *Mario Rossi (Speaker 1)* and the Summary uses the name.
- **Mark a moment** with ⌃⌥⌘M while recording: the passage gets a ⭐ in the Transcript and priority in the Summary.
- **Call suggestions**: a notification offers to start when a call app keeps the microphone, and to stop when it lets it go.
- **Silent Track warning**: the menu and a notification say when nothing is coming from the microphone or from the call.
- **Meeting languages**: 25 European languages in *Settings → Transcription*. One ticked is forced, several are detected.
- **Update check**: once a day Takku asks GitHub for the latest version and shows it in the menu. It can be turned off.
- **Recent meetings → Show all in Obsidian…**

## 0.1.5 (2026-10-09)

- The Summary calls you by your name instead of "Me". An unnamed participant appears as "Speaker N" only as who takes on an action.

## 0.1.4 (2026-10-07)

- **Speakers**: the Transcript tells the other participants apart (Speaker 1, Speaker 2…), and the Summary names them when the call makes clear who they are.
- The others' voice left in the microphone by echo cancellation no longer shows up in the Transcript as your words.

## 0.1.3 (2026-10-06)

- Every point of the Summary cites the time in the Transcript, and a Summary of a cut Transcript stops where the Transcript stops.

## 0.1.2 (2026-10-06)

- Notifications read the permission each time, so turning them on in System Settings works without restarting.

## 0.1.1 (2026-10-05)

- Install with Homebrew.
- Hardened Runtime: another process can no longer inject code into the app to record through its microphone and system audio permissions.

## 0.1.0 (2026-10-05)

First release.

- Records both sides of a call: the microphone, with echo cancellation, and the system audio.
- Transcribes on the Mac with Whisper (Large v3 Turbo, its full version, Small) or Parakeet v3, chosen and downloaded in Settings.
- Writes one note per meeting in the Obsidian vault, opened at the start for your personal notes, with the Summary at the top and the Transcript in its own file.
- Summary written by a provider you choose through any OpenAI-compatible API, with Profiles and keys in the Keychain, or no Summary at all.
- Templates for the Summary, a Vocabulary for names and jargon, Retry with another Template or Profile.
- Audio kept for 7 days, then deleted; Retry rebuilds the Summary from the Transcript in the vault.
- Global shortcut ⌃⌥⌘R, Open at login.
