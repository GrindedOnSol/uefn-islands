import collections, json, os, unreal

eas = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
actors = eas.get_all_level_actors()

groups = collections.defaultdict(list)
verse_and_key = []
for a in actors:
    lbl = a.get_actor_label()
    cls = a.get_class().get_name()
    loc = a.get_actor_location()
    pos = (round(loc.x, 1), round(loc.y, 1), round(loc.z, 1))
    if lbl.startswith("ES_"):
        parts = lbl.split("_")
        pref = "_".join(parts[:2]) if len(parts) >= 2 else lbl
        groups[pref].append((lbl, cls, pos))
    elif any(k in cls.lower() or k in lbl.lower() for k in ("spawn", "sanctum", "elemental", "daily", "lounge", "booth", "shop", "code", "crystal", "revive", "verse", "hub")):
        verse_and_key.append((lbl, cls, pos))

group_summary = {}
for k, items in sorted(groups.items()):
    xs = [p[2][0] for p in items]
    ys = [p[2][1] for p in items]
    zs = [p[2][2] for p in items]
    group_summary[k] = {
        "count": len(items),
        "min": [min(xs), min(ys), min(zs)],
        "max": [max(xs), max(ys), max(zs)],
        "sample": items[:5],
    }

ar = unreal.AssetRegistryHelpers.get_asset_registry()
cats = {
    "floors": ["floor", "tile", "marble", "slab", "platform", "plaza", "paver"],
    "walls_pillars": ["wall", "pillar", "column", "arch", "colonnade", "balustrade", "railing", "stair"],
    "booths_vault": ["counter", "booth", "kiosk", "pedestal", "chest", "vault", "gold", "treasure", "shelf", "display", "stall"],
    "lounge": ["couch", "sofa", "chair", "bench", "table", "planter", "screen", "monitor", "tv", "rug", "lamp"],
    "crystals_elemental": ["crystal", "gem", "spire", "obelisk", "statue", "torch", "brazier", "lantern", "fire", "flame", "water", "ice", "lava", "rock", "boulder", "portal", "rune", "altar"],
}
found_meshes = {k: [] for k in cats}
found_bp = {k: [] for k in cats}
found_mats = []

def is_safe(pkg):
    p = pkg.lower()
    if "/creative/devices/" in p or "/entity" in p or "chaosdebug" in p or "devicetest" in p:
        return False
    return p.startswith(("/game/creative/galleries/", "/game/athena/", "/game/building/", "/game/environments/", "/game/props/", "/engine/basicshapes/"))

for ad in ar.get_assets_by_class(unreal.TopLevelAssetPath("/Script/Engine", "StaticMesh"), True):
    pkg = str(ad.package_name)
    if not is_safe(pkg):
        continue
    name_l = str(ad.asset_name).lower()
    full = f"{ad.package_name}.{ad.asset_name}"
    for ck, kws in cats.items():
        if len(found_meshes[ck]) < 20 and any(w in name_l for w in kws):
            found_meshes[ck].append(full)
            break

for cls_name in ("BlueprintGeneratedClass", "Blueprint"):
    for ad in ar.get_assets_by_class(unreal.TopLevelAssetPath("/Script/Engine", cls_name), True):
        pkg = str(ad.package_name)
        if not is_safe(pkg):
            continue
        name_l = str(ad.asset_name).lower()
        full = f"{ad.package_name}.{ad.asset_name}"
        for ck, kws in cats.items():
            if len(found_bp[ck]) < 15 and any(w in name_l for w in kws):
                found_bp[ck].append(full)
                break

for cls_name in ("MaterialInstanceConstant", "Material"):
    for ad in ar.get_assets_by_class(unreal.TopLevelAssetPath("/Script/Engine", cls_name), True):
        pkg = str(ad.package_name)
        if not is_safe(pkg):
            continue
        name_l = str(ad.asset_name).lower()
        if len(found_mats) < 40 and any(w in name_l for w in ("emissive", "glow", "crystal", "marble", "gold", "obsidian", "fire", "lava", "ice", "water", "stone", "neon", "basicshape")):
            found_mats.append(f"{ad.package_name}.{ad.asset_name}")

out = {
    "total_actors": len(actors),
    "es_groups": group_summary,
    "verse_and_key": verse_and_key[:40],
    "static_meshes": found_meshes,
    "blueprints": found_bp,
    "materials": found_mats,
}
out_path = os.path.expanduser(r"~\probe_arch_out.json")
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(out, f, indent=2)
print("PROBE_ARCH_DONE", out_path, "total_actors=", len(actors), "es_groups=", list(group_summary.keys()), "mesh_counts=", {k: len(v) for k, v in found_meshes.items()}, "bp_counts=", {k: len(v) for k, v in found_bp.items()}, "mats=", len(found_mats))
