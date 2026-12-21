extends Node
## M4.1 headless verification: wood species have distinct market values, an
## unknown species falls back to the default (never valueless), and applying a
## species to a log sets its sell value.

var checks := {}


func _ready() -> void:
    checks["pine_value"] = WoodSpecies.log_value("pine") == 20
    checks["birch_value"] = WoodSpecies.log_value("birch") == 30
    checks["oak_value"] = WoodSpecies.log_value("oak") == 45
    checks["oak_is_premium"] = WoodSpecies.log_value("oak") > WoodSpecies.log_value("pine")
    checks["invalid_falls_back"] = WoodSpecies.log_value("mystery") == WoodSpecies.log_value("pine")
    checks["is_valid"] = WoodSpecies.is_valid("oak") and not WoodSpecies.is_valid("mystery")
    checks["all_species_count"] = WoodSpecies.all_species().size() == 3

    # applying a species to a real log sets its sell value
    var log := LogProp.new()
    WoodSpecies.apply_to_log(log, "oak")
    checks["apply_oak_sets_45"] = log.value == 45
    WoodSpecies.apply_to_log(log, "birch")
    checks["apply_birch_sets_30"] = log.value == 30
    WoodSpecies.apply_to_log(log, "nonsense")     # unknown -> default, never 0
    checks["apply_unknown_never_zero"] = log.value > 0

    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[species] ", str(checks))
    print("[species] === M4.1 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)