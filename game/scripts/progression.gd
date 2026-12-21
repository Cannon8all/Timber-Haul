extends Node
## M2.5 — progression. Work (delivering logs, finishing contracts, earning
## money) grants XP; crossing a threshold raises your tier. A tier never drops
## below what you've earned. Higher tiers gate the upgrades and contracts in
## M2.6 / M2.7 (they check `tier >= required`).

signal xp_changed(xp: int)
signal tier_up(tier: int)

const XP_PER_TIER := 500        # cumulative XP scale for each tier step
const XP_PER_MONEY := 10        # XP granted per unit of money earned

var xp := 0
var tier := 1


## Grant XP and advance as many tiers as it pays for. Never regresses.
func add_xp(amount: int) -> void:
    if amount <= 0:
        return
    xp += amount
    xp_changed.emit(xp)
    var rose := false
    while xp >= tier * XP_PER_TIER:
        tier += 1
        rose = true
    if rose:
        tier_up.emit(tier)


## Money earned from work also counts as progression.
func earn_money(amount: int) -> void:
    if amount > 0:
        add_xp(amount / XP_PER_MONEY)


## The tier a given XP total would sit at (for previews / UI).
func tier_for_xp(target_xp: int) -> int:
    var t := 1
    while target_xp >= t * XP_PER_TIER:
        t += 1
    return t