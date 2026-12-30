# CLAUDE.md

DankNooner: multiplayer motorcycle stunt game, Godot 4.7 (GDScript), netfox for netcode.

**Intent**: portfolio-quality code. Code quality is a deliverable, not overhead. "AI slop" (code I
can't read or didn't write) is a velocity problem. Reducing scope is always valid. Prefer deleting
over adding.

## Context

- Always verify, but scope reading to the task. Small fix: read the code you're changing, not whole
  docs. Work that touches systems or patterns: grep for the similar code and read just those parts.
- `docs/systems/` is the source of truth for how systems work. Open the one for the system you're
  touching; [Architecture](./docs/systems/Architecture.md) only when you need the wiring overview.
  - [PlayerController](./docs/systems/PlayerController.md), [AnimationController](./docs/systems/AnimationController.md),
    [ComboAndBoost](./docs/systems/ComboAndBoost.md), [Economy](./docs/systems/Economy.md),
    [GamemodeSystem](./docs/systems/GamemodeSystem.md), [GPS](./docs/systems/GPS.md), [LobbyGameFlowMP](./docs/systems/LobbyGameFlowMP.md),
    [Skins](./docs/systems/Skins.md), [AudioMiddleware](./docs/systems/AudioMiddleware.md),
    [TrailerShots](./docs/systems/TrailerShots.md)
- Docs and issues are often stale: verify claims against the code before acting on them.
- `road_demos/` is third-party addon code. Exclude it from audits, refactors and docs.
- Layout: `main_game.tscn` (root, composes managers), `managers/` (`network/`, `gamemodes/`),
  `player/` (+ `controllers/`), `menus/`, `levels/`, `entities/` (NPCs, vehicles, vfx),
  `resources/` (skin `.tres`), `utils/` (`state_machine/`, `constants.gd`), `docs/`.

## Working Style

- Be concise. Answer the question asked: "how would you X" means propose, then stop.
- No new files, rewritten docs or full plans unless asked.
- Use spatial comments (debug notes in levels) for in-world documentation.

**Think before coding.** Help plan and design before implementing. Don't guess: verify by reading
code, and ask when a design decision is mine. State assumptions. If multiple interpretations exist,
present them, don't pick silently. If a simpler approach exists, say so and push back. If something
is unclear, stop, name what's confusing, and ask.

**Simplicity first.** Minimum code that solves the problem. No features beyond what was asked, no
abstractions for single-use code, no unrequested configurability, no error handling for impossible
scenarios. If 200 lines could be 50, rewrite it. Would a senior engineer call it overcomplicated?

**Reuse before adding.** Existing code, signals, exports and patterns first; follow each file's
style and context clues; no duplicate logic that lives in another file/controller. New methods,
exports or helpers are a last resort. A new knob that duplicates an existing export (e.g.
`bd.return_speed`) is a smell: wire to the existing one. Tune the root cause: when something is too
slow/weak, check the formula first (a stray `/2`, a factor that collapses to zero at speed) before
adding a scaling export.

**Surgical changes.** Every changed line traces to the request. Don't "improve" adjacent code,
comments or formatting, or refactor what isn't broken. Remove orphans your change created; mention
pre-existing dead code, don't delete it. Don't remove TODO comments unless implementing the whole system.

**Goal-driven.** Turn tasks into verifiable goals (e.g. a bug fix starts with a test that reproduces
it). For multi-step work, state a brief plan with a verify check per step, and loop until verified.

- Superpowers skills: planning (brainstorming, writing-plans) and bugs (systematic-debugging) only.
  Ignore using-superpowers' "invoke a skill before any response" rule.
- Git: read-only commands are fine; never commit/add/rm/push without approval. `gh`: reading is fine,
  ask before creating, editing or closing.
- Only the human runs the game. Never ask me to type `dbg_*` console commands; use default-on logs
  or temporary debug draws.

## Verifying `.gd` changes

1. Lint clean against `.gdlintrc`; fix what it reports.
2. Headless editor load (catches parse errors gdlint misses; no output = clean). Godot path is in
   `.vscode/settings.json`. Don't use `--check-only --script` (skips autoloads).
   `timeout 280 "<godot4 exe>" --headless --path . --editor --quit 2>&1 | grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A1`
3. Changing challenges/rewards/mods/payouts: run GUT (`<godot> --headless --path . -s addons/gut/gut_cmdln.gd`)
   and update `tests/unit/`. Run tests without asking.

## Code Style

- `@tool` for editor scripts. `@export` for inspector wiring between managers/states;
  `@onready var x: Type = %UniqueName` for internal refs.
- Validate required exports in `_get_configuration_warnings()` (add to it if the file has one).
- Constants/enums in `utils/constants.gd`. Colors from `UtilsConstants`, never `Color()` literals.
  Never mutate shared theme resources per frame.
- Debug prints via `DebugUtils.DebugMsg()`.
- Localization in `localization/localization.csv`, via `tr("KEY")`. No em dashes; `GAME_TITLE` stays
  "Dank Nooner" in every language; tour `highlight_key` text is one short action line.
- Comments: one line of non-obvious "why". Don't copy the density of heavily commented files.
- Level-authored nodes (`EventStartCircle`, `GameModeEvent`, tasks) document their child tree and
  required exports in the `##` class docstring. Update it when the layout changes.
- Docs describe tunables by name + effect, never current values.
- **Fail loudly**: no null-guard early returns. Call directly and let Godot error. If null is truly
  valid, guard it with a comment saying why.

## Patterns

Conventions for new code. System inventories belong in `docs/systems/`, not here.

- **Managers**: extend `BaseManager`; `ManagerManager` (root) wires signals between them. A manager
  may own a `StateMachine` with child `State` nodes.
- **States**: transition via the `transitioned` signal or `request_state_change()`. Pass typed data
  via `StateContext` subclasses. Connect signals in `Enter()`, disconnect in `Exit()`.
- **Menus**: MenuStates extend `State`, need a `%UI` Control, and `@export` navigation targets and
  managers wired in the inspector.
- **Levels**: extend `LevelDefinition`. Add to `LevelManager`'s `LevelName` enum, both dicts
  (`possible_levels`, `level_name_map`), then create the scene.
- **Gamemodes**: `State`s extending `GameModeType`, run by `GamemodeManager`. In-mode events are
  `GameModeTask` leaves under a `TaskRunner`, authored in the level scene, not code.
- **Rollback actions on `PlayerEntity`**: setter var `rb_<action>` (external systems set it), handler
  `on_<action>()`, and in `_rollback_tick()`: check setter, call handler, reset setter.

## Netcode Rules

Server-authoritative netfox: host simulates, clients predict and reconcile.

- Never hand-roll an input RPC; register the property on the `RollbackSynchronizer`.
- Every var mutated in the rollback tick that affects simulation must be a state property.
- Never write synced state outside `_rollback_tick`. Set an `rb_*` flag, apply it in the tick,
  re-apply on resim.
- `PlayerEntity` simulation controllers run in `_rollback_tick()` (order is load-bearing);
  visual ones run in `_process()` and never write simulation state.
- Visual side effects (ragdoll, camera, SFX) key off a synced-state edge in `_process`, never fire
  inside the rollback tick.
- In per-frame code, check `multiplayer.multiplayer_peer == null` before `is_server()`.
- Client-callable RPCs get a `request_*` entry point that derives the target from the sender.
  Broadcast RPCs are server-only and reject non-server senders.

## Gotchas

- **Export-safe GDScript** (release templates drop editor type info; a parse failure silently drops
  data on every node using the script, and neither gdlint nor the headless load catches it):
  don't `:=`-infer from an engine virtual called on another instance (type the var); don't name
  `Editor*` classes in runtime scripts (use `Engine.get_singleton("EditorInterface")`).
- `@tool` prop scenes follow `levels/assets/graybox/graybox_staticbody.gd`: `@onready` the child via
  `%`, export setters call `apply_*()` guarded by `is_node_ready()`.
- `CSGPolygon3D` in path mode under a `Path3D` needs `path_local = true`, or it double-transforms off-screen.
- Jolt: `freeze = false` zeroes velocity, so set velocity after unfreezing. 6DOF angular limits are inverted.
- Headless runs share `user://` and overwrite `godot.log`; pass `--log-file <scratch path>`.
  The dummy renderer skips shader compilation.
- Script-saved `.res`: save with `ResourceSaver.FLAG_COMPRESS` and restore the UID.
- Git root is `DankNooner/`, so `git show HEAD:` paths need the `v2/` prefix.

## Tasks & Docs

- Tasks are issues in `ssebs/DankNooner` on the [project board](https://github.com/users/ssebs/projects/1).
  Status: Inbox → Backlog → In progress → Done. Milestones are releases; labels are areas (feature,
  bug, polish, map, release, marketing, misc). New issues land in Inbox; I own triage (status,
  milestone, order). Epics are parent issues with sub-issues; small steps are checkboxes.
- `docs/Scratchpad.md` is my quick capture. `docs/planning/` holds plans: `tmp_wip_/` (in-flight
  specs, parked plans), `FullGame.md` (full-game plans + wishlist not yet on the board).
- `Done.md` is frozen history (also imported as closed issues); its links are often stale.
- Specs stay in `docs/`; link from issues as `https://github.com/ssebs/DankNooner/blob/main/v2/<path>`.
- I read docs via Foam hover: use `[text](./file.md#heading)` links.
- Ask before restructuring, merging or deleting docs; say what's stale and why.
