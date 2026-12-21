extends Node
## M2.5 headless verification: work earns XP, XP raises tiers, a tier never
## regresses, and earning money counts as work.

var prog: Node
var checks := {}
var tier_ups := []


func _ready() -> void:
    prog = Node.new()
    prog.set_script(load("res://scripts/progression.gd"))
    add_child(prog)
    prog.tier_up.connect(func(t): tier_ups.append(t))


func _physics_process(_delta: float) -> void:
    _run()
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[prog] === M2.5 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _run() -> void:
    checks["starts_at_tier_1"] = prog.tier == 1 and prog.xp == 0

    prog.add_xp(500)                    # exactly one tier
    checks["tier_up_at_threshold"] = prog.tier == 2
    checks["tier_up_signal_fires"] = tier_ups.has(2)

    prog.add_xp(499)                    # just short of the next tier
    checks["no_premature_tier"] = prog.tier == 2

    prog.add_xp(1)                      # 1000 XP -> tier 3
    checks["tier_3_at_1000"] = prog.tier == 3

    # money earned counts as work, and the tier never regresses
    var tier_before: int = prog.tier
    prog.earn_money(2000)               # +200 XP
    checks["money_counts_as_work"] = prog.xp == 1200
    checks["tier_never_regresses"] = prog.tier >= tier_before

    # a big payout can jump several tiers at once
    prog.earn_money(10000)              # +1000 XP -> 2200 XP -> tier 5
    checks["big_payout_jumps_tiers"] = prog.tier == 5

    print("[prog] xp=%d tier=%d tier_ups=%s" % [prog.xp, prog.tier, str(tier_ups)])