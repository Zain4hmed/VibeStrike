extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func tap(code: Key) -> void:
    var key := InputEventKey.new()
    key.keycode = code
    key.pressed = true
    Input.parse_input_event(key)
    var release := InputEventKey.new()
    release.keycode = code
    release.pressed = false
    Input.parse_input_event(release)

func run() -> void:
    change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
    await scene_changed
    var role := "observer"
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--role="):
            role = arg.trim_prefix("--role=")
    var game = current_scene
    var deadline := Time.get_ticks_msec() + 20000
    while game.players.size() < 2 and Time.get_ticks_msec() < deadline:
        await process_frame
    if game.players.size() < 2:
        print("STANCE TEST: timed out joining")
        quit(1)
        return
    if role == "driver":
        await create_timer(0.5).timeout
        tap(KEY_C)
        await create_timer(1.0).timeout
        tap(KEY_Z)
        await create_timer(1.0).timeout
        tap(KEY_Z)
        await create_timer(0.4).timeout
        Input.action_press("move_forward")
        Input.action_press("sprint")
        await create_timer(0.9).timeout
        tap(KEY_C)
        await create_timer(0.15).timeout
        var pawn = get_first_node_in_group("player")
        var ok: bool = pawn != null and pawn.stance == 3
        print("STANCE TEST driver sliding ",ok)
        Input.action_release("move_forward")
        Input.action_release("sprint")
        await create_timer(2.0).timeout
        quit(0 if ok else 1)
    else:
        var seen := {}
        while Time.get_ticks_msec() < deadline:
            for pawn in game.players.values():
                if not pawn.local_control:
                    seen[pawn.stance] = true
            if seen.has(1) and seen.has(2) and seen.has(3):
                break
            await process_frame
        var ok := seen.has(1) and seen.has(2) and seen.has(3)
        print("STANCE TEST remote crouch/prone/slide ",ok," ",seen.keys())
        quit(0 if ok else 1)
