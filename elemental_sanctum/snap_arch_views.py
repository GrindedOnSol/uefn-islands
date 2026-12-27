r"""
Viewport camera helper for inspecting Elemental Sanctum 3D Architecture in UEFN.

Usage inside UEFN Python console:
    import snap_arch_views as v
    v.snap("hub_overview")   # hub_overview, booths, vault, lounge_cinema, spirals, code_terminal, arena_fire, boss_sanctum
"""

import json
import os
import unreal

REPORT_PATH = r"C:\Users\user\es_arch_build_report.json"


def move_viewport_camera(loc_xyz, rot_pyr):
    vec = unreal.Vector(float(loc_xyz[0]), float(loc_xyz[1]), float(loc_xyz[2]))
    rot = unreal.Rotator(roll=float(rot_pyr[2]), pitch=float(rot_pyr[0]), yaw=float(rot_pyr[1]))
    try:
        ues = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
        if ues is not None:
            ues.set_level_viewport_camera_info(vec, rot)
            return True
    except Exception:
        pass
    try:
        unreal.EditorLevelLibrary.set_level_viewport_camera_info(vec, rot)
        return True
    except Exception:
        return False


def snap(view_name="hub_overview"):
    if not os.path.exists(REPORT_PATH):
        print(f"SNAP_ERR: report not found at {REPORT_PATH}")
        return False
    with open(REPORT_PATH, "r", encoding="utf-8") as f:
        data = json.load(f)
    views = data.get("camera_viewpoints", {})
    if view_name not in views:
        print(f"SNAP_ERR: unknown view '{view_name}'. Available: {list(views.keys())}")
        return False
    v = views[view_name]
    ok = move_viewport_camera(v["loc"], v["rot"])
    print(f"SNAP_OK view={view_name} ok={ok} loc={v['loc']} rot={v['rot']}")
    return ok


if __name__ == "__main__":
    snap("hub_overview")
