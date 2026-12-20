extends SceneTree

var Rules:Script

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Rules = root.get_node("NetworkManager").get_script()
	_test_team_balance()
	_test_friendly_fire_and_protection()
	_test_match_threshold()
	print("PASS TDM rule tests")
	quit(0)

func _test_team_balance() -> void:
	assert(Rules.choose_balanced_team(0, 0, 0, 0) == 0, "blue preference should be honored when balanced")
	assert(Rules.choose_balanced_team(1, 0, 0, 0) == 1, "red preference should be honored when balanced")
	assert(Rules.choose_balanced_team(0, 2, 0, 0) == 1, "an imbalanced preference should be auto-balanced")
	assert(Rules.choose_balanced_team(-1, 1, 3, 0) == 0, "automatic assignment should choose the smaller team")
	assert(Rules.choose_balanced_team(-1, 2, 2, 1) == 1, "ties should alternate using the deterministic tie breaker")

func _test_friendly_fire_and_protection() -> void:
	assert(not Rules.teams_can_damage(0, 0, false, false), "friendly fire must be rejected")
	assert(not Rules.teams_can_damage(0, 1, true, false), "spawn protection must reject damage")
	assert(not Rules.teams_can_damage(0, 1, false, true), "dead players must reject further damage")
	assert(Rules.teams_can_damage(0, 1, false, false), "an unprotected living enemy can take damage")

func _test_match_threshold() -> void:
	assert(not Rules.has_team_won(4, 5), "four kills must not finish the match")
	assert(Rules.has_team_won(5, 5), "five kills should finish the match")
	assert(Rules.has_team_won(6, 5), "match remains won beyond the threshold")
