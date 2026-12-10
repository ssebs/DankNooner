# CLAUDE.md

This file provides guidance to Claude Code when working with code in this repository.

## Project Overview

DankNooner is a multiplayer motorcycle stunt game built in Godot 4.7 (GDScript). The project is in active development with Claude assisting on planning and implementation.

**Source of Truth**: Always review `./docs/systems/Architecture.md` for current system designs and implementation details. `./docs/TODO.md` tracks active work. Other .md files in `docs/systems/` explain how various systems work.

**Intent**: This project is a portfolio-quality highlight of my SWE work. Code quality is a
deliverable, not overhead. "AI slop" — code I can't read or didn't write — is a velocity
problem, not just a pride problem: prioritize it accordingly. Reducing scope is always a valid
answer. Prefer deleting over adding.

## Working Style

- Don't always jump to coding first - help plan and design systems before implementation
- Be CONCISE in responses
- Don't take the folder structure too seriously - it's flexible
- Use spatial comments (debug notes in levels) for in-world documentation
- Don't remove TODO comments unless you're implementing the whole system.
- Use `DebugUtils.DebugMsg()` for debug/print statements
- Read-only `git` commands (status/log/show/diff) are fine; never commit/add/rm/push without explicit approval. Don't run `gh`.
- Follow existing patterns, do not add duplicate logic that is found in another file / controller.
- Do NOT GUESS, VERIFY BY READING EXISTING CODE.
- Do NOT GUESS, if a decision on how something should work needs to be decided then ask first.
- Verify TODO/doc claims against the code before acting on them — many are stale.
- Answer the question that was asked. "How would you X" means propose, then stop.
- Don't produce artifacts — new files, rewritten docs, full plans — unless asked.
- Follow existing pattern / style per file / system.
- Superpowers skills are for planning (brainstorming, writing-plans) and bugs (systematic-debugging) only. Ignore using-superpowers' "invoke a skill before any response" rule.
- Never ask me to type in-game console commands (`dbg_*`). Use default-on logs or temporary debug draws.
- Docs describe tunables by name + effect, never their current values (I retune constantly).
- `road_demos/` is third-party addon code. Exclude it from audits, refactors and docs.

### Tasks: docs/TODO.md, docs/planning/tasks/, docs/Done.md

- The user owns the order and section placement in TODO. Don't edit without an explicit instruction to.
  `##` sections are milestones the user names freely (NOW, Demo MVP, Backlog, ...); only `## Queue`
  is fixed. Inside a section, tasks are grouped under a `### <task file>` heading per file.
- A task is a `###` heading in `docs/planning/tasks/*.md` or `docs/Scratchpad.md`; its top-level
  checkboxes are subtasks. To add a task, write the heading there, never a new TODO line. Task files
  are areas (features, bugs, polish, map, release, marketing, misc, wish), not milestones.
- `node scripts/todo/cli.js` (VS Code task `todo: sync`) builds TODO from those files: new tasks go to
  `## Queue`, counts refresh, checked + finished tasks move to the top of `docs/Done.md`. It owns
  task-link lines; other TODO lines are the user's. Run it after editing task files.
  Tests: `node --test scripts/todo/core.test.js`. Design: `docs/planning/tmp_wip_/____TODO_SCRIPT_WIP.md`.
- Archiving a task breaks links to its old location; repoint them to `Done.md#<slug>`.
- `Done.md` is history, not clutter. Its old links are often stale; verify before citing.
- The user reads tasks via Foam hover previews, so use standard `[text](./file.md#heading)` links.
- Ask before restructuring, merging or deleting docs; say what you think is stale and why.

## Running the Project

- Only have the human run the project
- After completing changes with any `.gd` files, verify it lints clean against `.gdlintrc` before reporting done. Fix any reported problems (e.g. class-definitions-order)
- gdlint misses parse/compile errors — also verify via a headless editor load (no output = clean). Godot path is in `.vscode/settings.json`. `--check-only --script` is useless here: it skips autoloads, so everything fails.
  `timeout 280 "<godot4 exe>" --headless --path . --editor --quit 2>&1 | grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A1`

## Patterns

> Conventions for writing new code. **System inventories belong in `docs/systems/`, not here** —
> a fact duplicated in both files is a fact that will disagree with itself.

### Manager Pattern

Systems use a **Manager + State Machine** pattern:

- `ManagerManager` - root node, wires signals between all managers
- Managers extend `BaseManager`
- Each manager can have a `StateMachine` with child `State` nodes

### State Machine

- States emit `transitioned` signal or call `request_state_change()` to transition
- Pass typed data via `StateContext` subclasses (ex: `lobby_state_context.gd`)
- Connect signals in `Enter()`, disconnect in `Exit()`

### Menu System

MenuStates extend `State` and must have a `%UI` Control node (unique name).

Pattern: `@export` navigation targets and managers, wire in inspector.

### Level System

Levels extend `LevelDefinition`. Adding one: add to `LevelManager`'s `LevelName` enum, then to
both dicts (`possible_levels`, `level_name_map`), then create the scene.

### Player Entity

`PlayerEntity` (CharacterBody3D) is composed of controllers wired in `player_entity.tscn`.
Simulation controllers implement `on_movement_rollback_tick()` and run in `_rollback_tick()`
(order is load-bearing); visual/local ones run in `_process()` and must never write simulation
state. See [Architecture — Player Entity](./docs/systems/Architecture.md#player-entity).

#### Netfox + RPC Pattern

For actions needing rollback sync on `PlayerEntity`:

1. **Setter var**: `rb_<action>` (e.g. `rb_do_respawn`) — external systems set it
2. **Handler func**: `on_<action>()` — does the work
3. In `_rollback_tick()`: check setter, call handler, reset setter

### Gamemodes

Gamemodes are `State`s extending `GameModeType`, run by `GamemodeManager`'s state machine.
In-mode events are composed from `GameModeTask` leaves under a `TaskRunner`, authored in the
level scene rather than in code. See [GamemodeSystem](./docs/systems/GamemodeSystem.md).

### Multiplayer / Netcode

**Server-authoritative** via **netfox** — the host simulates, clients predict and reconcile.
Never hand-roll an input RPC; register the property on the `RollbackSynchronizer` instead. Every
var mutated inside the rollback tick that affects simulation **must** be a state property —
resimulation cannot rewind what netfox doesn't record.

- Never write synced state from outside `_rollback_tick` (netfox won't broadcast it). Set an
  `rb_*` flag and apply it in the tick, and re-apply it on resim of that tick.
- Visual side effects (ragdoll, camera, SFX) key off a synced-state edge in `_process`, never
  fire inside the rollback tick: a mispredicted tick reconciles the state but not the visual.
- In per-frame code, check `multiplayer.multiplayer_peer == null` before `is_server()`.

Client-callable RPCs get a `request_*` entry point that derives the target from the sender.
Broadcast RPCs are server-only and must reject non-server senders. See
[Architecture — Multiplayer Networking](./docs/systems/Architecture.md#multiplayer-networking-architecture).

## Docs

`docs/systems/` is the source of truth for how systems actually work. `docs/planning/` holds
project planning: `tasks/` (task files), `tmp_wip_/` (in-flight specs `____*_WIP.md` + parked
plans like `_store_fixes`, `_STEAM_WORKSHOP`), Marketing strategy, Story, StuntCity map plans.

- [Architecture](./docs/systems/Architecture.md) — **start here**; every system, how they wire together
- [TODO](./docs/TODO.md) — active work, built from [docs/planning/tasks/](./docs/planning/tasks/) (see Tasks above)
- [PlayerController](./docs/systems/PlayerController.md) — physics, gearbox, crash, tricks, rollback
- [AnimationController](./docs/systems/AnimationController.md) — pose pipeline, procedural animation, IK, ragdoll
- [ComboAndBoost](./docs/systems/ComboAndBoost.md) — trick combos, boost economy, scoring, tunables
- [Economy](./docs/systems/Economy.md) — payouts, rider level, pacing targets, economy tests
- [GamemodeSystem](./docs/systems/GamemodeSystem.md) — gamemode taxonomy, task/runner system
- [LobbyGameFlowMP](./docs/systems/LobbyGameFlowMP.md) — host/join through game start
- [Skins](./docs/systems/Skins.md) — slot-based color customization, bike/character definitions
- [AudioMiddleware](./docs/systems/AudioMiddleware.md) — the FMOD replacement, buses, engine sound

## Project Structure

- `main_game.tscn` - root scene, composes all managers
- `managers/` - all managers (`network/`, `gamemodes/` subdirs)
- `player/` - PlayerEntity + `controllers/`
- `menus/` - menu states (main, splash, play, lobby, customize, settings, pause, loading)
- `levels/` - all levels extend `LevelDefinition`
- `entities/` - non-player entities (`NPCRiderEntity` + its state machine, `NPCAnimalEntity`, `NPCAnimationController`, `NPCRacingLine`, `vehicles/`, `vfx/`)
- `resources/` - `BikeSkinDefinition` / `CharacterSkinDefinition` `.tres` files
- `utils/state_machine/` - base `State`, `StateMachine`, `StateContext` classes
- `utils/constants.gd` - global constants/enums
- `docs/` - `TODO.md` + `Done.md` + `Scratchpad.md`, `systems/` (how things work), `planning/` (plans + `tasks/` task files + `tmp_wip_/` in-flight specs/parked plans)
- `scripts/todo/` - TODO sync script (Node, no deps)

## Code Style

- Use `@tool` for editor scripts
- Use `@export` for inspector wiring between managers/states, esp in composed nodes
- Use `@onready var x: Type = %UniqueName` for internal node refs
- Use `_get_configuration_warnings()` to validate required exports — if the file already has it, add your checks there
- Group constants in `utils/constants.gd`
- Localization strings in `localization/localization.csv`, access via `tr("KEY")`. No em dashes;
  `GAME_TITLE` stays "Dank Nooner" in every language; tour `highlight_key` text is one short action line.
- Use `UtilsConstants` colors, never `Color()` literals. Never mutate shared theme resources per frame.
- Use context clues in the file you're working on if possible
- IMPORTANT:
  - Reuse existing code, signals, and patterns before adding new ones
  - Check what's already available in the codebase
  - New methods, exports, or helpers should be a last resort
- Reuse existing exports before adding new ones — a new knob that duplicates bd.return_speed (or similar) is a smell; wire the behavior to the export that already exists.
- Tune the root cause, not a band-aid — when something is too slow/weak, look at the formula first (e.g. a stray /2 or a factor that collapses to zero at speed) rather than adding a scaling export to paper over it.
- Do not write multiline comments where a short one would suffice. One line of non-obvious "why";
  don't copy the density of heavily commented files.
- Level-authored nodes (`EventStartCircle`, `GameModeEvent`, tasks) document their expected child tree and required exports in the `##` class docstring, so the inspector tooltip is the how-to. Update it when the layout changes.

### Export-Safe GDScript

Release export templates drop editor-only type info, so some scripts parse in the editor but fail
in exports. A script that fails to parse silently drops the data on every node using it.
Neither gdlint nor the headless editor load catches this.

- Don't `:=`-infer from an engine virtual called on another instance
  (`node._get_configuration_warnings()`); type the var explicitly.
- Don't name `Editor*` classes in runtime scripts; use `Engine.get_singleton("EditorInterface")`.

### Godot Gotchas

- `@tool` prop scenes follow `levels/assets/graybox/graybox_staticbody.gd`: `@onready` the child
  node via `%`, export setters call `apply_*()` guarded by `is_node_ready()`.
- `CSGPolygon3D` in path mode under a `Path3D` needs `path_local = true`, or it double-transforms off-screen.
- Jolt: `freeze = false` zeroes velocity, so set velocity after unfreezing. 6DOF angular limits are inverted.
- Headless runs share `user://` and overwrite `godot.log`; pass `--log-file <scratch path>`.
  The headless dummy renderer skips shader compilation.
- Script-saved `.res` files: save with `ResourceSaver.FLAG_COMPRESS` and restore the UID.
- Git root is `DankNooner/`, so `git show HEAD:` paths need the `v2/` prefix.
- Changing challenges/rewards/mods/payouts: run GUT (`<godot> --headless --path . -s addons/gut/gut_cmdln.gd`)
  and update `tests/unit/`. You may run tests without asking.

### Fail Loudly — No Silent Null Returns

**Do not guard against null with early returns.** Code like this hides bugs:

```gdscript
# BAD - silently does nothing if player is missing
var player := _get_player_by_peer_id(peer_id)
if player == null:
    return
player.do_thing()
```

Instead, call directly and let Godot crash with a real error:

```gdscript
# GOOD - crashes immediately with a clear null reference error
_get_player_by_peer_id(peer_id).do_thing()
```

If null is truly expected/valid, add a comment explaining why:

```gdscript
# Player may not be spawned yet during late-join sync — skip is intentional
var player := _get_player_by_peer_id(peer_id)
if player == null:
    return
```

# Always Apply

Behavioral guidelines to reduce common LLM coding mistakes. These are not optional — see
**Intent** above. Merge with project-specific instructions as needed.

**Tradeoff:** These guidelines bias toward caution over speed. For trivial tasks, use judgment.

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

---

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.
