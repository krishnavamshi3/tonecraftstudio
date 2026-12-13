# ToneCraft interchange formats

Plain-text, human-editable, strictly validated. Parsers live in
`functions/tonecraft/domain/formats/` (pure; tests in `functions/tests/test_formats.py`).
Every error carries a line number so users can fix an uploaded file.

## 1. Transcript format (TCT v1) — song / rhyme / lullaby flow
Output of "Transcribe": the exact timeline scene planning consumes.

```
Type: transcript
Version: 1
Duration: 24            # total seconds of the audio file
Language: en

[00:00.0-00:08.0] instrumental | Opening Music
[00:08.0-00:16.5] lullaby | Verse 1 | Twinkle twinkle little star
[00:16.5-00:20.0] humming | Hook
[00:20.0-00:24.0] text | Interlude | Goodnight, little one
```
Segment line: `[start-end] kind | section | text`, times `MM:SS.s`.
- **kind**: `lullaby` (sung lyrics), `text` (spoken), `humming` (wordless vocal), `instrumental` (music only).
- `lullaby`/`text` require text; `humming`/`instrumental` must not have any.
- Segments are contiguous (no gaps/overlaps), start at 0, and end exactly at `Duration`.

## 2. Script format (TCS v1) — story flow
```
Type: storyscript
Version: 1
Title: The Sleepy Moon
Language: en
Style: Warm cozy storybook narration
Cast: Luna, Milo            # roster; the project's cast overrides it when validating

[Scene 1: Moonrise]
Duration: 12                # seconds, 1–15 (one video clip)
Mood: calm, wondering
Setting: A hilltop meadow at dusk
Characters: Luna, Milo
Camera: slow push-in, eye level
Audio: soft ukulele, crickets
Dialogue:
Narrator: The moon yawned over the hill.
Luna: "Good night, moon!"
Action:
Luna: waves up at the moon [0-4]      # [start-end] seconds within the scene (optional)
Milo: curls up in the grass [4-12]
```
Required per scene: `Duration`, `Mood`, `Characters`, `Camera`, and ≥1 Dialogue or Action line.
Rules: scenes numbered 1..N in order; every character/speaker must be in `Characters`
(`Narrator` is always allowed in Dialogue) and in the roster; action ranges ascend and fit
the scene duration. Optional: `Setting`, `Audio`. `#` lines are comments.
Each scene maps 1:1 to a generated clip: visual prompt (Setting/Action/Mood), audio prompt
(Audio + Dialogue for lip sync), characters, per-character action timing, and camera.

The legacy duration-free `lyric`/`storyscript` text from `/generate-script` is **not** valid TCS v1;
the AI script generator is updated to emit TCS in the story-flow slice.

### @Tags and locations (TCS v1 extension)
Every character and location has a stable `@Tag` derived from its name (`Mimi` → `@Mimi`,
`Living Room` → `@LivingRoom`; case-insensitive). In a script, `@Mimi` and `Mimi` are the same
character in `Cast`, `Characters`, Dialogue speakers and Action lines. New optional scene field
`Location: @LivingRoom`. When the caller supplies its libraries (project + global), any `Location:`
or inline `@Tag` mention (Setting, Dialogue, Action) that is not in them is a validation issue
("unknown tag '@X'" / "unknown location '@X'") so the creator fixes it before scenes are generated.
