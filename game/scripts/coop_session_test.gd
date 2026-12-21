extends Node
## M3.1 headless verification: the co-op session manages 1-6 players and a
## shared wood pool; it caps at 6 and a dropped player never loses the goal.

var session: Node
var checks := {}


func _ready() -> void:
    session = Node.new()
    session.set_script(load("res://scripts/coop_session.gd"))
    add_child(session)
    _run()
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[coop] ", str(checks))
    print("[coop] === M3.1 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _run() -> void:
    # six players join, a seventh is rejected (no overflow)
    var ids: Array = []
    for i in 6:
        ids.append(int(session.join("player%d" % i)))
    checks["six_players_joined"] = int(session.player_count()) == 6
    checks["session_full"] = bool(session.is_full())
    checks["seventh_rejected"] = int(session.join("seventh")) == -1
    checks["still_six"] = int(session.player_count()) == 6

    # shared wood accrues from every player and broadcasts each step
    var wood_events: Array = []
    session.wood_changed.connect(func(s): wood_events.append(int(s)))
    session.haul_wood(int(ids[0]), 10)
    session.haul_wood(int(ids[1]), 5)
    session.haul_wood(int(ids[2]), 7)
    checks["shared_wood_total"] = int(session.shared_wood) == 22
    checks["wood_broadcast"] = wood_events == [10, 15, 22]

    # a player leaving shrinks the roster but the shared goal remains
    session.leave(int(ids[0]))
    checks["roster_shrinks"] = int(session.player_count()) == 5
    checks["shared_wood_persists"] = int(session.shared_wood) == 22

    # hauling as a non-player is ignored
    session.haul_wood(999, 100)
    checks["ghost_haul_ignored"] = int(session.shared_wood) == 22