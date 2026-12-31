# Blackpowder — Android / Arceus X port

Standalone port of `endless runner.lua` for Android executors, built against the documented Arceus X API surface (`https://spdmteam.com/docs`). Same runner features as the desktop source: Sapper selection, melee, repair/building, navigation, team care, and optional webhook reporting.

## Arceus X differences handled in this port

- **No fast-flag or FPS-cap executor hooks.** Mobile optimization never calls `setfpscap`, `getfpscap`, `setfflag`, or `getfflag`. It changes only `UserGameSettings.SavedQualityLevel` and `Lighting.GlobalShadows`, and restores both on stop/reload. No scene traversal, no per-part rewrites, no `DescendantAdded` sweep.
- **No `filtergc` dependency.** Every `filtergc` lookup is feature-detected and wrapped in `pcall`. On Arceus X the hammer/animation controller is treated as optional: building still uses the Hammer `RemoteEvent`, and equipment handoff waits only for the hammer to actually parent to the character. Missing weapon controllers no longer block the builder or animation paths.
- **Connection inspection is optional.** Idle suppression through `getconnections` + `getfenv` runs only when both are present and is wrapped in `pcall`. On executors without them, the runner keeps its normal resume behavior and reports `idleStatus` without failing.
- **No unguarded `getgenv`.** Every component resolves `env` as `(type(getgenv)=='function' and getgenv()) or _G`, including the queued-restart bootstrap and webhook settings. Spoofed/missing functions are not called through a hard requirement.
- **`Drawing` stays optional.** Native in-world threat markers work without `Drawing`; ESP/Drawing paths already fail closed via `pcall`.
- **HTTP webhook optional.** Uses `request`, `http_request`, or `syn.request` when present. Missing transport reports a status and never interrupts gameplay.
- **File APIs optional.** Persistence token uses `writefile`/`readfile` only when both exist, inside `pcall`.
- **`queue_on_teleport` optional.** Continuous hopping remains gated on executor support and fails with a clear status instead of erroring the loop.

## Load on Arceus X

Upload/execute `endless runner.lua` directly, or use `loader.lua` with a URL your executor can fetch:

```lua
getgenv().GBWebhook = "" -- optional Discord webhook
getgenv().GBWebhookInterval = 3600 -- minimum 60 seconds
getgenv().GBMobileLowMode = true -- default; false opts out of mobile lightweight mode
loadstring(game:HttpGet("https://raw.githubusercontent.com/andycode1/blackpowder-android/main/loader.lua"))()
```

This repository is private, matching the source repo. If your executor cannot fetch private GitHub raw URLs, execute the local `endless runner.lua` file directly or host `loader.lua` + `endless runner.lua` at a reachable URL and update the loader line. Arceus X supports `game:HttpGet` and `loadstring` per its docs.

## Configuration

Set before loading:

```lua
getgenv().GBEndlessConfig = {
    hopWave = 25,
    targetWave = 20,
    maxTargetWave = 20,
    preferredClass = 'Sapper',
    minPlayers = 10,
    populationGrace = 45,
    preferredRegion = 'US West',
    preferredMap = '',
    refreshSeconds = 45,
    autoJoin = true,
    autoEquip = true,
    dryRun = false,
    hoppingEnabled = true,
    buildingEnabled = true,
    allowSoloBuilding = true,
    teamCareEnabled = true,
    manageIdle = true,
}
```

Stop and inspect with `getgenv().GBEndlessRunner.destroy()`, `.status`, `.wave`, `.deaths`, `.hops`, `.errors`, `.performance`, `.idleStatus`.

## Build

Source is embedded into the standalone bundle by `tests/build_endless_runner.py` (which also refreshes builder choke snapshots via `tests/build_builder.py`).

```bash
python3 tests/build_endless_runner.py
```

After navigation source changes run `python3 tests/build_navigation.py` first.

## Tests run for this port

```bash
python3 tests/arceus_compat_test.py
python3 tests/mobile_test.py
python3 tests/build_endless_runner.py
python3 tests/endless_bundle_test.py
python3 tests/endless_runtime_test.py
python3 tests/endless_lifecycle_test.py
python3 tests/builder_test.py
python3 tests/webhook_test.py
python3 tests/loader_behavior.py
python3 tests/kill_aura_test.py
python3 tests/parry_retry_test.py
python3 tests/rotation_suspension_test.py
python3 tests/charge_animation_test.py
python3 tests/navigation_bundle_test.py
luau tests/endless_policy_test.luau
luau tests/navigation_core_test.luau
```

Pre-existing upstream test fixtures (`loader_melee_test.py`, `construction_aura_test.py`, `cuirassier_test.py`, `swing_guard_handoff_test.py`, `build_handoff_test.py`/`build_approach_test.py`) fail unchanged against the source snapshot and were not modified for this port.

## Behavior notes carried from the source runner

- Allowed maps: Tyrolean Village → Hougoumont → La Haye Sainte → Irrenanstalt Schwarzbach. Unknown maps trigger departure.
- Public server policy requires 10–19 players at waves 0–20; automatic hop waits for sustained low population (below 10 for 45 seconds) and uses normal server join flows.
- Continuous hopping across teleports requires executor `queue_on_teleport`; without it the runner reports "cannot queue restart" and stays on the current server.
- Class limits and spawn windows still apply. The runner requests Sapper through the normal class change remote and waits for allowed respawn.
- Building uses normal Hammer requests, choke geometry checks, and server-authoritative limits. No health/position overrides are used.
- Team care requests Chaplain/medical help through normal game remotes and never edits health or infection values.
