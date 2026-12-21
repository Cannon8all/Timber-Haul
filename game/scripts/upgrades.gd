extends Node
## M2.6 — farm upgrades. Spend money to permanently improve the operation.
## Buying deducts money and applies a measurable effect. You can't buy what
## you can't afford (no softlock — just earn more), can't buy the same thing
## twice, and some upgrades need a higher progression tier (M2.5).

signal money_changed(money: int)
signal purchased(id: String)

const UPGRADES := {
    "trailer": {"name": "Bigger Trailer", "cost": 300, "tier": 1},
    "engine": {"name": "Tuned Engine", "cost": 500, "tier": 2},
    "saw": {"name": "Sharp Chainsaw", "cost": 250, "tier": 1},
}

var money := 0
var owned: Dictionary = {}
var progression: Node = null


func bind_progression(p: Node) -> void:
    progression = p


func add_money(amount: int) -> void:
    money += amount
    money_changed.emit(money)


func cost_of(id: String) -> int:
    if not UPGRADES.has(id):
        return 0
    return int(UPGRADES[id]["cost"])


func _tier_req(id: String) -> int:
    if not UPGRADES.has(id):
        return 0
    return int(UPGRADES[id]["tier"])


func can_buy(id: String) -> bool:
    if owned.has(id) or not UPGRADES.has(id):
        return false
    if progression != null and int(progression.tier) < _tier_req(id):
        return false
    return money >= cost_of(id)


func buy(id: String) -> bool:
    if not can_buy(id):
        return false
    money -= cost_of(id)
    owned[id] = true
    money_changed.emit(money)
    purchased.emit(id)
    return true


func owns(id: String) -> bool:
    return owned.has(id)


# --- observable effects (read by the game systems / UI) ---

func trailer_capacity() -> int:
    return 2 + (2 if owns("trailer") else 0)


func tractor_power() -> float:
    return 1.0 + (0.5 if owns("engine") else 0.0)


func saw_speed() -> float:
    return 1.0 + (0.5 if owns("saw") else 0.0)