extends Node
## M2.7 — the story/jobs board near the shack. Lists available contracts;
## completing one frees its slot and a different eligible job takes it, so
## there is always at least one job offered (no dead end). Higher-tier jobs
## unlock with progression (M2.5).

signal jobs_changed

const JOB_POOL := [
    {"id": "deliver_pulp", "desc": "Deliver a pulp load to the mill", "reward": 60, "tier": 1},
    {"id": "clear_creek", "desc": "Clear the creek crossing", "reward": 90, "tier": 1},
    {"id": "haul_timber", "desc": "Haul timber down the ridge", "reward": 120, "tier": 1},
    {"id": "bridge_repair", "desc": "Repair the bridge decking", "reward": 200, "tier": 2},
    {"id": "log_drive", "desc": "Run a log drive down the river", "reward": 260, "tier": 3},
]
const BOARD_SIZE := 2          # jobs shown at once (< tier-1 pool, so a
                               # completed job is always replaced by another)

var jobs: Array = []
var completed_count := 0
var last_completed := ""
var progression: Node = null


func bind_progression(p: Node) -> void:
    progression = p


func _ready() -> void:
    refill_board()


func _tier() -> int:
    if progression == null:
        return 1
    return int(progression.tier)


## Ids of jobs the current tier is allowed to take.
func eligible_ids() -> Array:
    var out: Array = []
    for t in JOB_POOL:
        if int(t["tier"]) <= _tier():
            out.append(String(t["id"]))
    return out


## Keep the board stocked up to BOARD_SIZE with eligible, unlisted jobs.
func refill_board() -> void:
    while jobs.size() < BOARD_SIZE:
        var picked := _pick_replacement()
        if picked.is_empty():
            break
        var entry: Dictionary = {
            "id": String(picked["id"]),
            "desc": String(picked["desc"]),
            "reward": int(picked["reward"]),
        }
        jobs.append(entry)
    jobs_changed.emit()


## Pick an eligible job that isn't already on the board, preferring one that
## isn't the job just completed (so a finished contract isn't instantly
## re-offered while another is available).
func _pick_replacement() -> Dictionary:
    for allow_recent in [false, true]:
        for t in JOB_POOL:
            if int(t["tier"]) > _tier():
                continue
            if not allow_recent and String(t["id"]) == last_completed:
                continue
            var on_board := false
            for j in jobs:
                if String(j["id"]) == String(t["id"]):
                    on_board = true
                    break
            if not on_board:
                return t
    return {}


## Complete a listed job: pay its reward, free the slot, restock it.
func complete_job(id: String) -> int:
    for i in jobs.size():
        if String(jobs[i]["id"]) == id:
            var reward := int(jobs[i]["reward"])
            completed_count += 1
            last_completed = id
            jobs.remove_at(i)
            refill_board()
            return reward
    return 0


func is_offered(id: String) -> bool:
    for j in jobs:
        if String(j["id"]) == id:
            return true
    return false