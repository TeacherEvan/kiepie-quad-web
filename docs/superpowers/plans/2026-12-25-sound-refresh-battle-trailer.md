# Kiepie Quad Sound Refresh + Battle Trailer Implementation Plan

> **For agentic workers:** Follow `superpowers:subagent-driven-development` task-by-task if the work is delegated; otherwise execute each task in order with the same test and review checkpoints.

**Goal:** Replace all twelve shipped gameplay sound effects with a distinctive, tested pack and deliver one truthful, polished, multi-vehicle Godot battle trailer privately in Telegram.

**Architecture:** Keep the existing sound IDs and player API stable; regenerate the complete pack deterministically, test it before swapping, and measure Godot's imported PCK size. Capture a real Arena scene offline with five roster-backed vehicle proxies, render short hero cut-ins from the actual GLBs in Blender, and assemble one captioned, scored and loudness-checked MP4. All outputs stay local to this feature worktree or the user's private media folder; no production backend, push, deployment or public post.

**Tech Stack:** Godot 4.3, Python standard library DSP + `unittest`, Blender 5.3/bpy, Pillow, FFmpeg/ffprobe, xvfb/llvmpipe.

**Spec:** `docs/superpowers/specs/2026-12-25-sound-refresh-battle-trailer-design.md`

## Global Constraints

- Isolated worktree: `/home/leandi-duplessis/github/worktrees/kiepie-quad-sound-refresh-battle-trailer`, branch `feat/sound-refresh-battle-trailer`, starting at `9c668c85894c7c03921fa5c2f5b8f2291cee4b97`.
- The pre-existing untracked `godot/tools/capture_highlight.gd` belongs to the user's main checkout. A copy is present in the worktree; preserve the original and make additive changes or create a sibling capture harness.
- Replace exactly the twelve registered gameplay SFX files and preserve all current keys and public `Sfx` method contracts. The separate guitar-score WAV is not being replaced.
- Capture only with `KIEPIE_MOCK_BACKEND=1`; do not contact or mutate live Talo services. Do not change the production multiplayer protocol or ship bots/gameplay changes.
- Runtime Web bundle cap: `5,242,880` bytes. Baseline root `index.pck` is `5,153,312` bytes; sound/import growth has only `89,568` bytes of headroom. Never change the cap or sacrifice sound quality silently.
- Trailer format: one integrated 16:9 1920×1080 30-fps H.264/yuv420p MP4, AAC stereo 48 kHz, target 45–60 seconds. Final master target is −14 LUFS integrated, TP ≤ −1 dBTP; use the gameplay-footage gate target `loudnorm=I=-14:TP=-2:LRA=11`.
- Show at least three distinct vehicle identities together in at least one readable battle shot and feature all five real playable models. Mark staged offline battle capture honestly; do not imply a live match.
- No merge, push, production export replacement, deployment, paid external service, or public publishing. Deliver the finished MP4 privately to this Telegram chat using a bare `MEDIA:` line.
- Do not overwrite any original sound until all replacement candidates are generated and validated; the original assets remain recoverable from the base revision.

---

## Task 1: Add failing-first sound-pack contract tests

**Files:**
- Create: `godot/assets/sfx/tests/test_generate_sfx.py`
- Modify later: `godot/assets/sfx/generate_sfx.py`

**Interfaces:** Tests import the actual generator module and call its stable `SOUNDS` registry, deterministic rendering function, and `write_wav`/pack generation entry point. The generator writes to a caller-supplied staging directory; its default CLI destination remains the existing asset directory.

- [ ] **Step 1: Write tests before changing the generator.** Cover exact sound-key inventory (twelve names), deterministic repeat output, 22,050-Hz mono 16-bit PCM format, finite bounded samples/no clipping, valid non-empty durations, nonzero transient energy for every one-shot, and an exactly seamless first/last engine-loop sample. Write the expected SFX names explicitly from the spec.
- [ ] **Step 2: Run the tests and record the red result.** Run `python3 -B -m unittest discover -s godot/assets/sfx/tests -p 'test_*.py' -v`; initial failure should be missing staging/deterministic API or the stronger contract, not an import error.
- [ ] **Step 3: Confirm the old source pack remains unchanged.** Save its SHA-256 manifest to the ignored feature workspace so rollback is evidence-based.

## Task 2: Build and verify the replacement SFX pack

**Files:**
- Modify: `godot/assets/sfx/generate_sfx.py`
- Create: `godot/assets/sfx/tests/test_generate_sfx.py`
- Candidate outputs: `$HOME/kiepie-highlights-build/staged-sfx/` (outside the live Godot asset tree)

**Interfaces:** Retain all existing sound filenames, `SOUNDS` semantics, 22,050-Hz mono 16-bit format, fixed random seed and default invocation. Add an explicit output-directory argument/function for tests and staging. All sounds are deterministic and locally synthesized; do not download samples or add packages.

- [ ] **Step 1: Implement the minimum DSP changes for the new contract:** multi-layer mechanical transient; separate crack/body/tail; richer impacts and explosion low/body/high components; less synthetic tonal UI/pickup/kill cues; recognizable turbo/respawn/engine; subtle deterministic pitch/material variation within generated one-shot layers; short anti-click fades; periodic engine loop with exact seam. Keep file duration/total bytes compact enough for the PCK budget.
- [ ] **Step 2: Run the test suite.** `python3 -B -m unittest discover -s godot/assets/sfx/tests -p 'test_*.py' -v`; require all tests green.
- [ ] **Step 3: Generate a complete candidate pack into staging only.** Assert exactly twelve expected WAVs were produced; write a manifest with sample rate, channels, duration, peak/RMS, byte size and SHA-256 for each.
- [ ] **Step 4: Decode and listen to a representative audition reel.** Create one level-matched A/B audition with engine → primary → rocket → meteor → impacts → kill → pickup/respawn → turbo → UI; keep the prior pack in the A/B as reference. Inspect waveforms for clicks/clipping and confirm effect identities are distinct. No pack swap before this review.

## Task 3: Atomically install the SFX pack and add an offline regression gate

**Files:**
- Modify: all 12 `godot/assets/sfx/*.wav` and tracked `.import` settings only after Task 2 passes
- Modify: `godot/tools/run_gates.sh`
- Create: `godot/tools/verify_sfx.gd` or a Python gate wrapper if required for the pure-Python checks
- Modify: `AGENTS.md`, `docs/project-plan.md` gate count, `docs/task-status.md` after verification

- [ ] **Step 1: Capture base-revision checksums and create a rollback directory outside `godot/`.** Stage all new files under a temporary sibling folder and verify the complete set has the exact twelve expected names before any replace.
- [ ] **Step 2: Replace the WAV set atomically as one migration.** Move staged files to the runtime SFX directory only after completeness is verified. Preserve exact public names so `Sfx.gd` consumers continue to resolve. Import any changed WAV settings using the Godot editor/headless importer, never by fabricating `.sample` cache files.
- [ ] **Step 3: Measure imported resource cost.** Re-export to an isolated temporary Web bundle. Require `index.pck <= 5,242,880` bytes; record size delta and import compression settings. If it exceeds the budget, try verified IMA ADPCM import compression and audition again. Stop before relaxing the cap or degrading quality.
- [ ] **Step 4: Add a non-vacuous test/gate.** Assert all registered SFX paths load as `AudioStreamWAV`, expected bus/API routes still exist, engine loop mode works per duplicated stream, and generated source tests pass. Add it to the full gate runner; update all documented gate totals only after the new suite passes.
- [ ] **Step 5: Run the new audio-focused gate, `_check_scripts.gd`, full Godot gate suite, and staged export check.** Tests must cover legacy IDs and method contracts without referencing live accounts.

## Task 4: Add a deterministic offline multi-rider capture harness

**Files:**
- Create: `godot/tools/capture_battle_trailer.gd` (or carefully extend the copied capture harness without losing its existing solo-shot behavior)
- Create: `godot/tools/verify_battle_capture.gd` if a fast headless regression gate is needed
- Create: capture logs/contact sheets under `$HOME/kiepie-highlights-build/battle-preview/`

**Interfaces:** Use `Arena.tscn`, `ArenaNet.gd`, `NetworkedBike.gd`, `VehicleRegistry.gd`, actual GLB models, existing weapon/VFX code and frame-driven capture. Configure a mock battle roster before ArenaNet sync; explicit vehicle preferences are valid for all five models. Keep capture tool under test/harness scope; no production networking or damage rules change.

- [ ] **Step 1: Write/run a headless roster/proxy regression test first.** In an offline mock scene, set five distinct roster rows (QUAD, NARDUS, BIG-BEN F1, EVAN THE SKELETON, LEA UNICORN), instantiate Arena, sync proxies, and assert five simultaneous visible, correctly named/modelled actors after valid state snapshots. Assert mock mode is active and no live lobby/network request occurs.
- [ ] **Step 2: Verify red behavior of the new test before adding the harness fix.** Confirm it fails on a missing/misassigned/uninitialized actor or absent harness API, not on a test parse error.
- [ ] **Step 3: Implement a staged timeline with at least three actors on screen together.** Compose a hero entrance, forward approach, attack volley, one dodge/impact, counterattack and clear payoff. Use real existing remote projectile setup where safe; frame-step each actor, keep accepted state tick monotonic, and render no fake HUD.
- [ ] **Step 4: Make the battle repeatable and one-shot.** Add named shot selection, run identifiers, explicit markers, bounded frame count, complete mock-state cleanup, and failure exit on a missing actor or wrong vehicle.
- [ ] **Step 5: Run a 1280×720 preview capture at 30 fps.** Confirm exit 0, MARK frame range, all five identities load, and at least three distinct riders are simultaneously visible in a battle shot.
- [ ] **Step 6: Extract labelled contact sheets + peak-frame crops.** Inspect every candidate and remove occluded/cropped/unreadable sequences before final-resolution capture.

## Task 5: Render Blender cinematic vehicle cut-ins

**Files:**
- Create: `src/render_kiepie_trailer_cutins.py` or a dedicated private render script under `$HOME/kiepie-highlights-build/source/`
- Sources: the five actual tracked GLBs under `godot/assets/`
- Outputs: `$HOME/kiepie-highlights-build/cinematic/`

- [ ] **Step 1: Create an import/framing test using one GLB.** Check actual imported mesh bounds in Blender world coordinates, material texture contrast, transparent/alpha modes, and camera NDC margins before rendering a hero shot.
- [ ] **Step 2: Render one low-sample preview and inspect it.** Use Blender Cycles on CPU for appearance-critical materials; do not use flat Workbench as final. Confirm the vehicle is fully framed, silhouette separates from the background, no reversed/upside-down axes or clipped decals.
- [ ] **Step 3: Build a reusable cinematic rig.** Import each vehicle GLB, preserve its real materials, create a dark arena-like studio with warm amber + cyan rim lights and controlled smoke/particle accents, and use short measured camera dolly/orbit moves. Typeset all words in post, not Blender-generated text textures.
- [ ] **Step 4: Render identity cut-ins and one group/showdown plate.** Keep renders sequential and preview first; save camera, render engine/samples, dimensions and source asset names in the manifest.
- [ ] **Step 5: Build and review a labelled contact sheet.** Require five recognizable vehicle identities and no clipping or black/flat output before using any Blender plate.

## Task 6: Design and assemble the trailer timeline and sound mix

**Files:**
- Create: `src/assemble_kiepie_battle_trailer.py` or `$HOME/kiepie-highlights-build/source/assemble_trailer.py`
- Create: timeline/story manifest and audio stems under `$HOME/kiepie-highlights-build/final/source/`

- [ ] **Step 1: Write the exact 45–60 s beat map before rendering.** Use hook → five real vehicle hero cuts → three-or-more-rider shared combat → launch/impact climax → truthful CTA. Ensure all cuts land on 0.5-second beat multiples at 30 fps; captions are short, stroked, high-contrast and boxless. Mark staged offline footage subtly and accurately.
- [ ] **Step 2: Add tests for timeline integrity.** Verify total duration range, every cut on a 15-frame boundary, complete coverage/no gaps, only registered on-disk clip/plate refs, and no fabricated numeric claims. Verify fail-first on one off-grid/missing-clip fixture.
- [ ] **Step 3: Extract gameplay audio once per clip.** Use the Movie Maker capture's real audio range by frame MARK; do not duplicate the same cannon/explosion by mixing a second identical copy of the game SFX. Keep the regenerated sound pack, guitar score, and editorial transition layers as named separate stems.
- [ ] **Step 4: Build a battle-specific music/SFX master.** Arrange the existing electric-guitar score with a measured crossfade/dynamic build, duck it under key game impacts, add only the exact SFX accents needed, and retain vehicle audio clarity. Keep stems and mixing notes for revision.
- [ ] **Step 5: Audition a 10–15 s review mix.** Compare against source, inspect loudness/true peak, and ensure the cannon/enemy attack isn't masked. Correct the mix before rendering the complete timeline.
- [ ] **Step 6: Render an assembly review at 1280×720.** Create one complete low-resolution video and contact sheet from approved gameplay captures + Blender cut-ins + final type/mix; watch the whole sequence once. Reject gaps, black frames, duplicate audio events, unreadable captions, wrong models or dead beats.

## Task 7: Capture finals, encode master and Telegram transfer copy

**Files:**
- Outputs: `$HOME/kiepie-highlights-build/final/Kiepie-Quad-Battle-Trailer-1080p.mp4`
- Outputs: `$HOME/kiepie-highlights-build/final/Kiepie-Quad-Battle-Trailer-Telegram.mp4`
- Poster/contact sheet: `$HOME/kiepie-highlights-build/final/Kiepie-Quad-Battle-Trailer-Poster.jpg`

- [ ] **Step 1: Capture only approved gameplay shots at 1920×1080.** Keep fixed 30 fps/mock backend, verify all five actor model IDs and the same three-plus simultaneous battle roster. A failed actor load invalidates the take.
- [ ] **Step 2: Render Blender finals sequentially.** Use only approved material/camera settings; confirm no clipped vehicle or text.
- [ ] **Step 3: Compose the single complete trailer.** H.264 High Profile, yuv420p, 30 fps, 48 kHz AAC stereo, +faststart; encode final master with a visually clean CRF suitable for 1080p and a second Telegram-friendly CRF 24–28 version if needed.
- [ ] **Step 4: Run fresh technical QC on both MP4s.** `ffprobe`: dimensions, codec, frame rate, duration, pixel format and audio streams. `ffmpeg -v error -i <file> -f null -` full decode. `loudnorm=print_format=json` measure integrated LUFS and true peak. Require no decode errors, black/gap frames, clipping or unintended dead air.
- [ ] **Step 5: Visually QC the final file, not just its input clips.** Create a time-labelled one-frame-per-second contact sheet; inspect open, vehicle reveal, battle, climax and CTA full-resolution crops. Ensure the actual integrated final film still shows five identities and the shared battle.
- [ ] **Step 6: Check Telegram copy size and file readability.** Never send an unverified partial file. Keep higher-quality master local if the transfer copy is the delivered version.

## Task 8: Final gates, project bookkeeping and Telegram delivery

**Files:** `AGENTS.md`, `docs/project-plan.md`, `docs/task-status.md`, only if the sound migration/gate change is verified.

- [ ] **Step 1: Re-run full `bash godot/tools/run_gates.sh --no-build` after the final sound/import/gate edit.** Require every gate green and record the actual output count; do not weaken existing assertions.
- [ ] **Step 2: Re-run the Python SFX/timeline tests, staged export PCK size check, final media ffprobe+full-decode+loudness checks, and verify all twelve WAVs imported.**
- [ ] **Step 3: Update repository audio/gate docs and task-status with observed results only.** Leave root production `index.*` unchanged; no commit to shared main, push, deploy, publish or account interaction.
- [ ] **Step 4: Deliver one bare `MEDIA:/absolute/path` line for the Telegram trailer.** Add a bare poster-image MEDIA line if it is useful; chat text accurately states staged offline capture, sound-pack replacement status, duration and any limits.

---

## Plan self-review

- Spec coverage: twelve-effect complete replacement (Tasks 1–3); all five identities + three-way live shot (Tasks 4–5); Blender cut-ins (Task 5); score/SFX composition and single timeline (Task 6); 1080p final + Telegram copy + poster (Task 7); test/gate/docs/delivery (Task 8).
- Dependency order: SFX tests → generator/candidate → atomic install/gate; capture harness tests → preview → Blender/timeline integration; review mix → final captures/encode → final QC/delivery.
- Safety: existing checkout stays untouched; original assets live in base revision; only isolated branch gets sound edits; all network operations use mock; there is no deploy/push/public publish step.
- Risk to resolve before Task 3: imported bundle headroom. Plan requires measured PCK cost and verified compression first; exceeding cap is a stop, never an excuse to delete model content or raise the limit.
