# Editing the Level 1 map

The gameplay scene uses merged static meshes to keep rendering efficient. Edit the separate source layout, then rebuild those batches after saving.

## Move, rotate, duplicate or remove objects

1. Open `scenes/maps/level1_layout.tscn` in Godot.
2. In the Scene dock, expand `Level1Layout`. Its child groups contain the individual environment pieces from `level1.glb`, with names such as `076-shipping-container`, `064-workbench`, `000-palisade-bay`, and `099-conifer-tall`.
3. Select a group node to move the whole object and its mesh parts together. Use **W** to move, **E** to rotate and **R** to scale. Use **Ctrl+D** to duplicate a selected object, or **Delete** to remove it. Save with **Ctrl+S**.
4. To add a replacement, drag a `.glb` or `.tscn` asset from the FileSystem dock into the scene. You can also duplicate another matching group already in the layout.

## Apply layout edits to the game

After saving the layout, rebuild the optimized scene used by the game. In PowerShell, run:

```powershell
& "C:\Path\To\Godot_v4.8-stable_win64_console.exe" --headless --path "C:\Development\fps-arena" --script "res://tools/rebuild_level1_visuals.gd"
```

Replace the Godot executable path with the location where Godot 4.8 is installed. Reload the project after the command finishes. The next game run and Web export use the rebuilt layout.

## Collision and spawns

Spawn markers are directly editable under `SpawnPoints` in `scenes/maps/level1.tscn`. The simple collision shapes for the ground, outpost fence, main building and large cover are defined in `scripts/environment/level1.gd`. If you move a wall, fence or solid cover prop in the layout, update its corresponding collision shape there too so players cannot walk through it.
