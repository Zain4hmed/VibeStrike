# Halo Arena rooms

The playable map is Halo Arena. The existing Railway service and `coop` map identifiers retain their original names. Local Offline Play starts a solo match without a dedicated server. Local Wi-Fi and Internet join the shared rooms. Every client in one room shares a server, eight player slots, a wave counter and an enemy roster. There are no private sessions. Keep Railway at one replica.

- Wi-Fi invite: http://192.168.1.4:8081/?room=wifi
- Internet invite: https://warehouse-production-e071aa8d.up.railway.app/?room=internet

The LAN address belongs to the current PC. If it changes, update WIFI_HOST in scripts/environment/main.gd and the serving command. HTTP builds use the page hostname. The public HTTPS build navigates to the LAN site for local play. Use the Wi-Fi invite directly if the browser blocks local network navigation.

## Restart local services after a reboot

From the project root in PowerShell, use two terminals. The Wi-Fi server stays independent of Railway.

    & C:/Development/Godot/Godot_v4.8-stable_win64_console.exe --headless -- --server --map=coop --port=9081

    python tools/serve_coop.py 192.168.1.4/24

## Build

Export the Web preset to .godot/coop-web/index.html before starting the local HTTP service on a fresh checkout. For Railway, copy only tools/railway/Dockerfile, Caddyfile and run.sh into an empty staging directory and put that same Web export under web/ inside it. Deploy the staging directory to service warehouse, project warehouse-survival. The container supplies both HTTPS game content and the /coop WebSocket route behind Railway on port 8080. The Godot authority listens internally on 9082. Update the server and client together whenever changing the protocol or map build. The Halo build uses `halo-rooms-11`.

## Checks

Run tests/warehouse_targeting.gd with the command in its header. For room isolation, connect two clients per endpoint, verify each reports 2/8, and confirm a kill in one room does not increment the other. A wave resets after the last player leaves.
