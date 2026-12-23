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
## Phase 4.5 — a job is only offered when the world can actually see its
## objective: the creek crossing (mission_clear) and timber hauls (the mill
## counts delivered logs). Pulp, bridges and log drives have no objective
## in this valley, so they never reach the board.
const WORLD_OBJECTIVES := ["clear_creek", "haul_timber"]


func eligible_ids() -> Array:
    var out: Array = []
    for t in JOB_POOL:
        if int(t["tier"]) <= _tier() and WORLD_OBJECTIVES.has(String(t["id"])):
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
    # Phase 4.5: no "allow recent" fallback — with only two jobs in the
    # world having objectives, re-offering a finished contract instantly
    # would be the only way to keep the board full, and that is exactly
    # what completed_job_replaced guards against. The board shrinks
    # instead; jobs come back once another completes.
    for t in JOB_POOL:
        if int(t["tier"]) > _tier():
            continue
        if not WORLD_OBJECTIVES.has(String(t["id"])):
            continue
        if String(t["id"]) == last_completed:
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


## Phase 4.5 — objective reporters: the mill counts delivered logs,
## mission_clear reports the creek done. A reported objective completes
## its job (if listed) and pays through objective_completed.
signal objective_completed(id: String, reward: int)

var delivered_logs := 0
const HAUL_TARGET := 3


func report_logs_delivered(count: int) -> void:
    delivered_logs += count
    if delivered_logs >= HAUL_TARGET and is_offered("haul_timber"):
        delivered_logs = 0
        _complete_by_objective("haul_timber")


func report_creek_cleared() -> void:
    if is_offered("clear_creek"):
        _complete_by_objective("clear_creek")


func _complete_by_objective(id: String) -> void:
    var reward := complete_job(id)
    if reward > 0:
        objective_completed.emit(id, reward)


func is_offered(id: String) -> bool:
    for j in jobs:
        if String(j["id"]) == id:
            return true
    return false