# <img src="./v2/resources/img/Logos/DankNoonerLogo_TextIconOnly.png" alt="DankNoonerLogo" height="128">


[![.github/workflows/build.yml](https://github.com/ssebs/DankNooner/actions/workflows/build.yml/badge.svg)](https://github.com/ssebs/DankNooner/actions/workflows/build.yml) [![GitHub Release](https://img.shields.io/github/v/release/ssebs/DankNooner?sort=semver&display_name=release)](https://github.com/ssebs/DankNooner/releases)

**An open-world motorcycle game about doing every stupid thing you'd never try in real life.**

Realistic controls meet arcade tricks: progressive braking, balance point wheelies, ragdoll crashes, and more. Weave through traffic doing 12'oclock wheelies, do FMX tricks off ramps, race friends online, and upgrade your bikes to show them off.

![gameplay gif from v2.0.66](img/dank-nooner-v66.webp)

## Play

> Best played with a controller! But Keyboard + Mouse works too

- **Steam:** [Dank Nooner on Steam](https://store.steampowered.com/app/5416370/Dank_Nooner/)
- **Discord:** [discord.gg/HCe4XcCFw3](https://discord.gg/HCe4XcCFw3)
- **V1 POC (wheelie balance):** [itch.io](https://theofficialssebs.itch.io/dank-nooner-poc)

## V2 Status

V2 is the multiplayer open-world rewrite, in active development. For live progress see [docs/TODO.md](./v2/docs/TODO.md).

What works today:

- Free roam multiplayer over Steam (invites, lobby codes) or WebRTC (NAT punch via a signaling server, no port forwarding)
- Server-authoritative physics with client prediction and rollback (netfox)
- Manual gearbox with clutch, RPM, and progressive braking (or automatic)
- 18 tricks: wheelies, stoppies, flips, 360s, superman, kickflip, burnouts, bunny hops, drift wheelies, and more
- Trick combos that earn boost, plus near-miss tricks for close calls with traffic
- Crash detection, ragdoll, and speed wobbles
- Gamemodes: Race, Stunt Race, Time Attack, Wheelie-only race, Trick Battle, Megaramp Trick Comp, and Ragdoll Launch, with mid-race challenges and a live leaderboard
- Racing AI that does tricks and uses items (easy/hard), racing through street traffic
- Stunt Race items: bat, shotgun, oil slick, deployable ramp, gas can, and Rally Up
- Fuel-up minigame at gas stations before races and in free roam
- NPC traffic that follows baked lanes through intersections and stops at traffic lights
- In-world garage: earn money from events, spend it on bike and character skins, color slots, mods, and horns
- Progression: rider XP unlocks bikes, daily and per-bike challenges unlock skins, career stats
- Tutorial level that teaches the controls and tricks
- Music, with controls in the pause menu
- IK rider animation that adapts per bike (hand and foot markers per `BikeSkinDefinition`)
- Custom engine audio that blends with RPM, plus exhaust pops and burbles, positional for other riders
- Remappable controls, minimap, plus quick and full respawn

What's next: [TODO.md](./v2/docs/TODO.md) has the current work, grouped by milestone. The big ones:

- Steam demo (Next Fest, June '27)
- Larger map (Highside Island) for the full release
- Story mode (V3)

<!-- TODO: short clip or screenshot of multiplayer free roam -->

## From V1 to V2

V1 was a single-mechanic POC: hold a wheelie as long as you can without flipping. It validated that the balance-point feel was fun on its own ([play it on itch](https://theofficialssebs.itch.io/dank-nooner-poc)). V2 keeps that core feel and builds an open world, multiplayer, and a full trick system around it.

| Phase | Status      | Notes                                                                                                                                        |
| ----- | ----------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| V1    | Complete    | Wheelie balance POC on itch + standalone player controller ([v1.0](https://github.com/ssebs/moto-player-controller-godot/releases/tag/v1.0)) |
| V2    | In progress | Multiplayer open-world rewrite. Track work in [TODO.md](./v2/docs/TODO.md)                                                          |
| V3    | Planned     | Story mode, quests, full polish                                                                                                              |

Source for each version lives in [v1/](./v1/) and [v2/](./v2/).

<details>
<summary>POC repos that fed into V2</summary>

- [multiplayer-poc-godot](https://github.com/ssebs/multiplayer-poc-godot) - lobby and player sync
- [inverse-kinematics-poc](https://github.com/ssebs/inverse-kinematics-poc) - IK rider animations
- [moto-player-controller-godot](https://github.com/ssebs/moto-player-controller-godot) - controls, physics, tricks, ragdoll
- [danknoonersignalserver](https://github.com/ssebs/danknoonersignalserver/) - WebRTC signaling for NAT traversal (`docker pull ssebs/danknoonersignalserver:latest`)

</details>

## Docs

Design notes and current status live in [v2/docs/](./v2/docs/):

- [TODO](./v2/docs/TODO.md) - active work by milestone, built from the task files in [planning/tasks/](./v2/docs/planning/tasks/) by `v2/scripts/todo/`; finished work moves to [Done](./v2/docs/Done.md)

How the systems work ([v2/docs/systems/](./v2/docs/systems/)):

- [Architecture](./v2/docs/systems/Architecture.md)
- [GamemodeSystem](./v2/docs/systems/GamemodeSystem.md)
- [StuntRaceGamemode](./v2/docs/systems/StuntRaceGamemode.md)
- [PlayerController](./v2/docs/systems/PlayerController.md)
- [ComboAndBoost](./v2/docs/systems/ComboAndBoost.md)
- [AnimationController](./v2/docs/systems/AnimationController.md)
- [AudioMiddleware](./v2/docs/systems/AudioMiddleware.md)
- [LobbyGameFlowMP](./v2/docs/systems/LobbyGameFlowMP.md)
- [Skins](./v2/docs/systems/Skins.md)
- [Progression](./v2/docs/systems/Progression.md) / [Economy](./v2/docs/systems/Economy.md)

Planning ([v2/docs/planning/](./v2/docs/planning/)):

- [Story](./v2/docs/planning/Story.md)
- [Marketing](./v2/docs/planning/Marketing.md)
- [StuntCity map rework](./v2/docs/planning/stunt_city_planning/MAP_REWORK.md)

## Media

V1 player controller demo:

[![Gameplay Demo (moto-player-controller)](https://img.youtube.com/vi/zCvxL6z0aGQ/hqdefault.jpg)](https://youtu.be/zCvxL6z0aGQ)

V1 multiplayer POC:

![Multiplayer Demo (multiplayer-poc-godot)](https://raw.githubusercontent.com/ssebs/multiplayer-poc-godot/main/img/Multiplayer-POC.gif)

<!-- TODO: replace/extend with V2 media once something is stable enough to not rot -->

## License

[AGPL](./LICENSE)
