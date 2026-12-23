extends Node
## M2.6 headless verification: upgrades cost money, apply observable effects,
## can't be bought without funds or twice, and are gated by progression tier.

var up: Node
var prog: Node
var wallet: TimberEconomy
var checks := {}


func _ready() -> void:
    up = Node.new()
    up.set_script(load("res://scripts/upgrades.gd"))
    add_child(up)
    # Phase 1.2 — upgrades no longer owns a balance; bind the economy wallet.
    wallet = TimberEconomy.new()
    add_child(wallet)
    up.bind_wallet(wallet)
    prog = Node.new()
    prog.set_script(load("res://scripts/progression.gd"))
    add_child(prog)
    up.bind_progression(prog)


func _physics_process(_delta: float) -> void:
    _run()
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[up] === M2.6 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _run() -> void:
    var cap0: int = up.trailer_capacity()          # 2 before the upgrade
    up.add_money(300)
    checks["can_afford_trailer"] = bool(up.can_buy("trailer"))
    var bought: bool = up.buy("trailer")
    checks["buy_deducts_money"] = bought and int(up.money) == 0
    checks["trailer_owned"] = bool(up.owns("trailer"))
    checks["capacity_effect"] = int(up.trailer_capacity()) == cap0 + 2   # 2 -> 4

    # one-time only
    up.add_money(1000)
    checks["no_double_buy"] = not bool(up.buy("trailer"))

    # can't buy what you can't afford — returns false, no softlock
    up.money = 0
    checks["no_buy_without_funds"] = not bool(up.buy("saw"))            # saw costs 250

    # tier gating: the engine needs progression tier 2
    up.add_money(1000)
    checks["tier_gate_blocks"] = not bool(up.can_buy("engine"))         # still tier 1
    prog.add_xp(500)                                                    # -> tier 2
    checks["tier_gate_opens"] = bool(up.can_buy("engine"))

    print("[up] money=%d owned=%s cap=%d power=%.1f" \
        % [int(up.money), str(up.owned), int(up.trailer_capacity()), float(up.tractor_power())])