# Blackpowder — Android / Arceus X port

Standalone port of `endless runner.lua` for Android executors, built against the documented Arceus X API surface (`https://spdmteam.com/docs`). Same runner features as the desktop source: Sapper selection, melee, repair/building, navigation, team care, and optional webhook reporting.

## Zero configuration on mobile

No `GBEndlessConfig` table, webhook URL, or mode flag is required. On Android/Arceus X the port auto-detects mobile via `UserInputService:GetPlatform()` / touch input and runs the lightweight visible-world mode by default. Defaults live in `endless_runtime.luau` and apply automatically. Desktop stays unchanged. Optional overrides are described below only if wanted later.

## Arceus X compatibility

Every executor API used by the bundle is matched to the documented Arceus X surface (`spdmteam.com/docs`):

- **Documented functions used:** `getgenv`, `loadstring`, `writefile`, `readfile`, `getconnections`, `getscriptenvs`, `getsenv`, `gettenv`, `filtergc`, `queue_on_teleport`, `request` / `http_request`, `Drawing`, `game:HttpGet`.
- **Idle suppression:** uses the documented Arceus path — `getconnections` + `gettenv(connection.Thread)` with module environment from `getscriptenvs` / `getsenv` (no `getfenv`, which is absent from the Arceus X API).
- **Ultra-low mobile graphics + 60 FPS request:** uses the documented Arceus X `getfpscap`/`setfpscap` pair verified by `pcall` to request 60 FPS and restores the old cap on stop. Sets `SavedQualityLevel` to lowest, disables global shadows, environment diffuse/specular, shadow softness, water reflection, terrain effects, particle emitters, trails, beams, smoke, fire, sparkles, dynamic lights, post-processing effects, atmosphere haze, and clouds via one bounded `workspace:QueryDescendants` call. Every changed property is restored on stop. No `setfflag`/`getfflag` and no per-part rewrite or descendant listener.
- **`filtergc` optional and guarded:** every lookup is wrapped in `pcall` and feature-detected; building still uses the Hammer `RemoteEvent`, and missing weapon controllers only skip cosmetic animations.
- **Hardened optional APIs:** `queue_on_teleport` absence reports a clear status rather than erroring; `writefile`/`readfile` persistence is guarded; webhook HTTP is optional; `Drawing` ESP falls back to native threat markers when unavailable.
- **No legacy executor names:** no `getfenv` call and no `syn` fallback.

## Load on Arceus X

Upload/execute `endless runner.lua` directly, or use `loader.lua` with a URL your executor can fetch:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/andycode1/blackpowder-android/main/loader.lua"))()
```

No config block is needed. The loader sets mobile defaults automatically before fetching the standalone runner. For a webhook, uncomment the two `getgenv().GBWebhook...` lines in your auto-execute file and insert your URL — lines starting with `--` are comments and do nothing.

This repository is public, so the raw URL works directly from Arceus X without authentication. Arceus X supports `game:HttpGet` and `loadstring` per its docs. Updates pushed to `main` are picked up the next time the loader runs.

## Auto-execute folder

Put **`endless runner.lua`** directly in the executor's auto-execute folder for instant offline start. Alternatively, put `loader.lua` there: since the repo is public it fetches the latest `endless runner.lua` on launch.

Auto-execute safety: after `game:IsLoaded()` the runner waits up to 15 seconds for Blackpowder's `ReplicatedStorage.ServerBrowserEvent`. If it is not present (any other game), the runner shuts down without changing graphics settings, without connecting game listeners, and leaves `GBEndlessRunner.status = 'not Blackpowder; stopped'`. Mobile settings and webhook setup only start after the game is confirmed.

## Optional overrides (not required)

Only set these if you want to change defaults. Skip this entire section on mobile.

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
