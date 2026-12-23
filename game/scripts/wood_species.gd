class_name WoodSpecies
extends Node
## M4.1 — Wood species & market values. Different trees yield logs of
## different quality and the mill pays per species, so choosing which tree to
## fell becomes a real decision. This is an additive layer over the existing
## per-log value (LogProp.value): it deepens the logging economy without
## touching the validated felling physics.

const SPECIES := {
    "pine":  {"label": "Pine",  "log_value": 20},   # common softwood, modest
    "birch": {"label": "Birch", "log_value": 30},   # lighter hardwood, worth more
    "oak":   {"label": "Oak",   "log_value": 45},   # dense premium hardwood
}
const DEFAULT_SPECIES := "pine"


## Market value of one log of `species`; unknown species fall back to default.
static func log_value(species: String) -> int:
    if SPECIES.has(species):
        return int(SPECIES[species]["log_value"])
    return int(SPECIES[DEFAULT_SPECIES]["log_value"])


static func is_valid(species: String) -> bool:
    return SPECIES.has(species)


static func all_species() -> Array:
    return SPECIES.keys()


## Apply a species to a log: sets its sell value. Unknown species use the
## default so a log is never valueless (no softlock / no dead end).
static func apply_to_log(log: Node, species: String) -> void:
    if log == null:
        return
    log.set("value", log_value(species))
    log.set("species", species if is_valid(species) else DEFAULT_SPECIES)


## Deterministic species for a stable tree id: the same tree is always the
## same species across sessions and saves (Phase 2.7).
static func species_for_id(id: int) -> String:
    var keys := all_species()
    return String(keys[absi(id) % keys.size()])