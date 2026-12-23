extends Node
## Phase 5.1 — settings and launch requests shared between the main menu
## and the running game. Settings persist in user://settings.cfg.

const SAVE_PATH := "user://save.json"
const CFG := "user://settings.cfg"

var master_volume := 1.0        ## 0..1
var mouse_sensitivity := 1.0    ## multiplier on the base rad/px
var continue_request := false   ## game._ready loads the save when set
var load_path := SAVE_PATH


func save() -> void:
    var f := ConfigFile.new()
    f.set_value("video", "master_volume", master_volume)
    f.set_value("video", "mouse_sensitivity", mouse_sensitivity)
    f.save(CFG)


func load_cfg() -> void:
    var f := ConfigFile.new()
    if f.load(CFG) != OK:
        return
    master_volume = f.get_value("video", "master_volume", 1.0)
    mouse_sensitivity = f.get_value("video", "mouse_sensitivity", 1.0)
    apply_audio()


func apply_audio() -> void:
    if AudioServer.get_bus_index("Master") >= 0:
        AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))


func has_save() -> bool:
    return FileAccess.file_exists(SAVE_PATH)
