# VibeStrike

A cooperative first-person zombie survival game built with Godot 4.8 and GDScript. **Halo Arena** is the current playable map. Survive waves together, collect the Victory SMG, and share the health and ammo drops.

**[Play the Internet room](https://warehouse-production-e071aa8d.up.railway.app/?room=internet)** · [Open the lobby](https://warehouse-production-e071aa8d.up.railway.app/) · [Short host guide](docs/warehouse-rooms.md)

| Goal | Start here |
| --- | --- |
| Test alone or run two clients on one PC | [Local development](#local-development) |
| Invite phones, tablets or PCs on the same network | [Local Wi-Fi](#local-wi-fi) |
| Update the public game | [Railway deployment](#railway-deployment) |
| Continue development or diagnose a failed join | [Maintainer guide](#maintainer-guide) |

## Game status

**Local Offline Play** starts a solo Halo Arena match directly from the main menu. It uses the same pickups, supplies, controls and survival features as co-op. Solo waves start with two zombies, grow to six per wave and allow up to three alive at once. No game server is required. A Web browser still needs the exported game files to load.

Each dedicated server runs **one shared room for up to eight players**. The Wi-Fi and Internet rooms have separate players, zombies and wave counters. Everyone using the same endpoint joins the same match. The wave resets when the last player leaves. The village and team deathmatch code remain in the repository outside the current lobby.

- The server simulates movement, validates combat and assigns zombie targets. Nearby melee threats take priority and the swarm can redistribute when a player dies or leaves. Clients predict local movement and interpolate remote snapshots.
- Start with the pistol. Look near the starting area at the west side of the arena for the SMG. Each player can collect their own second weapon. Walk over health and ammo supplies between waves.
- Desktop controls include WASD, mouse look, left-click fire, Space to jump and Shift to sprint. Use **E** to pick up, **1 / 2** to switch and **R** to reload. Empty magazines reload automatically with reserve ammo.
- On an Xbox-style controller use **X** to interact, **Y** to switch and **B** to reload. Press **C** or **Ctrl** to crouch, **Z** to toggle prone, and **C** while sprinting to slide. On a controller use right-stick click for crouch or slide and D-pad down for prone. Touchscreens have **CROUCH** and **PRONE** buttons. Hold RUN and tap CROUCH to slide.

## Arena assets

The playable arena uses the supplied Halo GLB, with textures resized to a maximum of 1024 pixels for Web performance. Collision and the single-layer ground navigation grid are baked separately. The legacy `warehouse` and `coop` map identifiers remain in networking for compatibility with existing launch commands. All clients and servers must use the matching `halo-movement-12` build.

To regenerate the assets from the original GLB, install Pillow and run the following from the project root. Import the GLB in Godot before baking.

~~~powershell
python -m pip install Pillow
python tools/prepare_halo_map.py 'C:\Users\zaina\Downloads\halo_3_map_-_retextured_and_remodelled_4k_pbr.glb' assets/maps/halo/arena.glb
& $godot --headless --editor --import --path . --quit
& $godot --headless --path . --script tools/bake_halo_collision.gd
& $godot --headless --path . --script tools/bake_halo_ground.gd
& $godot --headless --path . --script tests/halo_arena_test.gd
~~~

The navigation bake covers ground within the configured height range. Upper levels and overlapping walkable floors require a multi-layer navigation system. Check the original asset's licensing before publishing it.

## Local development

These examples use Windows PowerShell. Install Git, Godot **4.8 stable** with its console executable, and Python 3.12 for browser hosting. For Web builds install the matching 4.8 export templates through Godot's **Editor → Manage Export Templates**. Use the standard engine with GDScript.

Clone once if the project folder does not exist. For an existing checkout, skip the clone.

```powershell
git clone https://github.com/Zain4hmed/VibeStrike.git C:\Development\fps-arena
```

Run this setup block in **each new PowerShell window**. Adjust the paths for your machine.

```powershell
$root = 'C:\Development\fps-arena'
$godot = 'C:\Development\Godot\Godot_v4.8-stable_win64_console.exe'
Set-Location $root
& $godot --version
git status -sb
```

Import assets on first checkout and after asset updates. Wait for import to finish before launching clients. You can also open [project.godot](project.godot) in the editor.

```powershell
& $godot --headless --path $root --import
& $godot --headless --path $root --quit-after 8
```

### Run on one PC

Select **Local Offline Play** in the main menu for solo testing. The commands below start a multiplayer test on one PC. **Terminal 1** runs the authority. Leave it open. The Wi-Fi server also listens on network interfaces, so restrict inbound access to trusted devices.

```powershell
& $godot --headless -- --server --map=coop --port=9081
```

Wait for the server log to show port `9081` and map `coop`. In **Terminal 2** launch a native client. Repeat in another terminal to test a second player.

```powershell
& $godot -- --join=127.0.0.1 --port=9081
```

The standalone `--` separates engine options from game arguments. The server tells the joining client which map to load. Use Ctrl+C in the server terminal to stop it after testing.

### Build the Web client

Run from the project root with the [Web preset](export_presets.cfg). Rebuild after game, asset or hostname changes. The generated directory under `.godot` is ignored by Git. The root-level `index.*` files are an older export location and can be stale.

```powershell
New-Item -ItemType Directory -Force .godot/coop-web | Out-Null
& $godot --headless --export-release Web .godot/coop-web/index.html
if ($LASTEXITCODE -ne 0) { throw 'Web export failed' }
Get-ChildItem .godot/coop-web/index.*
```

For a **browser on this PC only**, leave Terminal 1 running and serve the export in another terminal.

```powershell
python -m http.server 8081 --bind 127.0.0.1 --directory .godot/coop-web
```

Open [the loopback invite](http://127.0.0.1:8081/?room=wifi). Stop this HTTP process before starting the LAN helper. Serve only the export directory to keep project files private.

## Local Wi-Fi

1. Build the Web client and start the dedicated server from [Run on one PC](#run-on-one-pc) once on the host.
2. Find the host's active Wi-Fi IPv4 address and prefix. Replace `192.168.1.4/24` below with yours. The [LAN helper](tools/serve_coop.py) accepts private IPv4 networks with prefix length 24 or greater and restricts access to that subnet.
3. Run the helper in a second terminal on the host.

```powershell
Get-NetIPAddress -AddressFamily IPv4 | Format-Table InterfaceAlias,IPAddress,PrefixLength
python tools/serve_coop.py 192.168.1.4/24
```

4. Share **http://192.168.1.4:8081/?room=wifi** with the host IP substituted. The printed `?mode=coop` link also works. Each device opens the URL in a WebGL 2 browser. No installation or IP typing inside the game is required.
5. Keep both processes running and the host awake. Allow TCP **8081** (HTTP) and **9081** (WebSocket) on the private LAN only. Avoid guest Wi-Fi with device isolation. No router port forwarding is needed.

The HTTP client uses the page hostname for `ws://HOST:9081`. The native lobby and the public HTTPS page's Wi-Fi shortcut use `WIFI_HOST` in [main.gd](scripts/environment/main.gd). If the host changes, update that constant and rebuild affected clients. The public shortcut navigates to the local HTTP site. If a browser blocks that navigation, open the LAN invite directly. A phone's `localhost` refers to the phone.

## Railway deployment

The public game uses a **single Railway service with one replica**. Multiple replicas would split the in-memory match. Replacing a running deployment can interrupt players and reset the wave. Confirm the release window and available credits before uploading.

| Existing destination | Value |
| --- | --- |
| Project | `warehouse-survival` (`57dc8d2f-3944-4eed-b78a-c672d3df55f4`) |
| Environment | `production` |
| Service | `warehouse` (`4c03e4b2-ca5e-4d71-971a-2586eec29e98`) |
| Public domain | `warehouse-production-e071aa8d.up.railway.app` |
| Public networking target | HTTP port `8080` |
| Game socket | `wss://warehouse-production-e071aa8d.up.railway.app/coop` |

Railway handles public TLS. [Caddy](tools/railway/Caddyfile) serves the exported files on port 8080 and proxies `/coop` to Godot on `127.0.0.1:9082`. Keep 9082 internal. The [Dockerfile](tools/railway/Dockerfile) downloads and verifies Godot 4.8 for Linux and compresses Web assets. [run.sh](tools/railway/run.sh) launches both processes and exits if either fails. Godot loads the same `web/index.pck` as the browser with `--server --internet --port=9082`. No separate Linux game export or database is required.

### Prepare a release

Start at the project root after a successful [Web build](#build-the-web-client). Install the [Railway CLI](https://docs.railway.com/cli) or use the existing local executable. Sign in with an account that has access to the project. Never commit login credentials or tokens.

```powershell
$rail = if (Test-Path .godot/railway-cli/railway.exe) {
    (Resolve-Path .godot/railway-cli/railway.exe).Path
} else {
    (Get-Command railway -CommandType Application).Source
}
& $rail login
& $rail whoami
```

Create a clean upload folder. The upload root must contain exactly `Dockerfile`, `Caddyfile`, `run.sh` and `web/`. Uploading the repository root or `tools/railway` alone will give Docker the wrong build context.

```powershell
$ErrorActionPreference = 'Stop'
$stage = Join-Path $root ('.godot/warehouse-deploy-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path "$stage/web" -Force | Out-Null
Copy-Item tools/railway/Dockerfile,tools/railway/Caddyfile $stage
$scriptText = [IO.File]::ReadAllText("$root/tools/railway/run.sh")
[IO.File]::WriteAllText("$stage/run.sh", $scriptText.Replace("`r`n","`n"))
Copy-Item .godot/coop-web/index.* "$stage/web/"
foreach ($file in 'index.html','index.js','index.wasm','index.pck') {
    if ((Get-Item "$stage/web/$file").Length -eq 0) { throw "Empty $file" }
}
Set-Location $stage
Get-ChildItem -Recurse -File
```

### Publish to the existing service

From inside the new staging directory, link it and inspect the destination. **Stop if the project, environment or service differs from the table.**

```powershell
& $rail link --project 57dc8d2f-3944-4eed-b78a-c672d3df55f4 --environment production --service warehouse
if ($LASTEXITCODE -ne 0) { throw 'Railway link failed' }
& $rail status
```

The next command uploads the staged build to production. Record the deployment ID. A detached upload can return before the build finishes.

```powershell
& $rail up . --path-as-root --service warehouse --detach --json
& $rail service status --json
& $rail logs --lines 30
```

For build failures run `& $rail logs DEPLOYMENT_ID --build --lines 30` with the returned ID. After success, check the server listening log and open the [Internet invite](https://warehouse-production-e071aa8d.up.railway.app/?room=internet) in a fresh browser tab. Verify two clients see one another and share a wave. Return to the source tree with `Set-Location $root`.

### Deploy a fork to a new account

Create an empty Railway project and a service named `warehouse`. In the service's public networking settings generate a domain targeting port **8080**. Keep one replica. Set `PUBLIC_HOST` in [main.gd](scripts/environment/main.gd) to that bare hostname without a scheme or path. Otherwise the Internet button will still connect to the original service. Rebuild Web, prepare a new staging folder and use your own project ID, environment and service in the link and upload commands. Share `https://YOUR-DOMAIN/?room=internet`.

### Push source changes to GitHub

GitHub stores the source on [Zain4hmed/VibeStrike](https://github.com/Zain4hmed/VibeStrike), branch `master`. The release workflow above uploads a separate build with Railway CLI. A documentation-only change needs no game deployment.

```powershell
Set-Location $root
git remote -v
git status -sb
git diff -- README.md
git add -- README.md
git diff --cached
git commit -m "Document Warehouse setup and deployment"
git push origin master
```

Review the branch and staged files before committing. For gameplay work, stage the specific source files you changed and use an appropriate commit message. Never force-push over other contributors' work.

## Maintainer guide

| Task | Start in |
| --- | --- |
| Room buttons, invite parsing, map selection and host constants | [main.gd](scripts/environment/main.gd) |
| Dedicated startup, compatibility handshake, RPCs and player state | [network_manager.gd](scripts/network/network_manager.gd) |
| Arena layout and zombie simulation | [halo_arena.gd](scripts/environment/halo_arena.gd) and [coop_swarm.gd](scripts/environment/coop_swarm.gd) |
| Input and local prediction | [player_controller.gd](scripts/player/player_controller.gd) |
| Weapon slots and interaction | [offline_slots.gd](scripts/environment/offline_slots.gd) |

Before editing, inspect `git status -sb` and preserve existing work. The approved first-person weapons, gloves, animations, camera FOV and attachment transforms are locked. Check the [viewmodel baseline](docs/VIEWMODEL_LOCK_BASELINE_SHA256.txt) before touching related systems. Keep server validation intact. For incompatible networking changes update `NETWORK_PROTOCOL_VERSION` and `NETWORK_BUILD_ID`, then release matching clients and servers together.

### Verification

Run the [targeting test](tests/warehouse_targeting.gd) from the project root on a free test port.

```powershell
& $godot --headless --script tests/warehouse_targeting.gd -- --server --map=coop --port=19181
```

Expect `Balanced assignments 4/4`, `Retargeted true` and `Melee priority true`. Then check actual browser play. Connect two clients to each room, confirm the player count, collect the SMG, reload and kill a zombie. Verify kills and wave changes stay in their room. Disconnect a player and confirm the remaining client sees them leave.

| Symptom | Check |
| --- | --- |
| Server reports `Already in use` | Run `Get-NetTCPConnection -State Listen -LocalPort 9081,8081` and identify the owning process. Coordinate before stopping a live room. |
| HTTP loads but joining times out | Check the dedicated server, port 9081, subnet and firewall. A successful page load only verifies HTTP. |
| RPC checksum, argument count or compatibility errors | Check for an older server still listening. Rebuild Web, restart the matching server and reload all browser tabs without cache. |
| Railway page loads but the game disconnects | Inspect both process logs, the domain's target port, the `/coop` route and the compiled `PUBLIC_HOST`. |
| Docker cannot copy files or Bash reports invalid options | Inspect the staged root, verify `web/index.pck` exists and keep `run.sh` in LF format. |
