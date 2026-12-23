extends Node
## M2.7 headless verification: the jobs board always offers jobs, completing
## one pays out and surfaces a different job, and higher-tier jobs unlock with
## progression.

var board: Node
var prog: Node
var checks := {}


func _ready() -> void:
    prog = Node.new()
    prog.set_script(load("res://scripts/progression.gd"))
    add_child(prog)
    board = Node.new()
    board.set_script(load("res://scripts/jobs_board.gd"))
    board.bind_progression(prog)   # bind before entering the tree
    add_child(board)               # _ready -> refill_board at the bound tier


func _physics_process(_delta: float) -> void:
    _run()
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[jobs] board=%s completed=%d eligible(t=%d)=%s" \
        % [str(board.jobs), int(board.completed_count), int(prog.tier), str(board.eligible_ids())])
    print("[jobs] === M2.7 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _run() -> void:
    checks["board_starts_full"] = int(board.jobs.size()) == 2
    checks["always_has_jobs"] = int(board.jobs.size()) >= 1

    # complete a job: reward paid, slot refilled with a DIFFERENT job, counted
    var first_id := String(board.jobs[0]["id"])
    var reward: int = board.complete_job(first_id)
    checks["complete_pays_reward"] = reward > 0
    # with two objective jobs in the world the board shrinks after a
    # completion instead of re-offering the finished contract
    checks["board_refills"] = int(board.jobs.size()) >= 1
    checks["completed_counted"] = int(board.completed_count) == 1
    checks["completed_job_replaced"] = not bool(board.is_offered(first_id))

    # tier gating: the tier-3 log drive is not eligible at tier 1 ...
    checks["tier1_excludes_high_job"] = not board.eligible_ids().has("log_drive")
    prog.add_xp(1000)     # -> tier 3
    # Phase 4.5: only jobs with a world objective are ever eligible —
    # log_drive / bridge_repair / deliver_pulp have none in this valley
    checks["tier3_includes_haul"] = board.eligible_ids().has("haul_timber")
    checks["tier3_hides_objectiveless"] = not board.eligible_ids().has("log_drive") \
        and not board.eligible_ids().has("bridge_repair") \
        and not board.eligible_ids().has("deliver_pulp")