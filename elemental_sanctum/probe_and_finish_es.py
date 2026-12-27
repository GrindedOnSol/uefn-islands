import unreal, os

lines = []
def p(msg):
    lines.append(str(msg))
    print(str(msg))

# 1. List ALL assets under /ElementalSanctum (this includes CreativeDevices/ Verse devices!)
try:
    es_assets = unreal.EditorAssetLibrary.list_assets("/ElementalSanctum", recursive=True, include_folder=False)
    p(f"ES_ASSETS_COUNT={len(es_assets)}")
    for a in es_assets[:80]:
        p(f"ES_ASSET|{a}")
except Exception as e:
    p(f"ES_ASSETS_ERR|{e}")

# 2. Check Verse /_Verse mount paths via AssetRegistry
ar = unreal.AssetRegistryHelpers.get_asset_registry()
try:
    for prefix in ["/ElementalSanctum", "/_Verse"]:
        arr = ar.get_assets_by_path(prefix, recursive=True)
        p(f"AR_PATH|{prefix}|COUNT={len(arr)}")
        for ad in arr[:40]:
            p(f"AR|{ad.package_name}.{ad.asset_name}|CLS={ad.asset_class_path.asset_name}")
except Exception as e:
    p(f"AR_ERR|{e}")

# 3. Check exact catalog matches for barrier, creature, vfx
cat_path = r"C:\Users\user\uefn_crd_catalog.txt"
if os.path.exists(cat_path):
    cat = [l.strip() for l in open(cat_path, encoding="utf-8", errors="ignore") if l.strip()]
    p(f"CATALOG_LINES={len(cat)}")
    for kw in ["barrier", "creature", "vfx"]:
        hits = [l for l in cat if kw in l.lower()]
        p(f"CAT_HITS|{kw}|COUNT={len(hits)}")
        for h in hits[:15]:
            p(f"CAT|{kw}|{h}")
else:
    p("CATALOG_MISSING")

# 4. Try to find & spawn the 7 Verse devices directly from /ElementalSanctum assets!
VERSE_NAMES = [
    "elemental_roguelike_manager",
    "code_terminal_keypad",
    "daily_rewards_device",
    "hub_lounge_cinema",
    "lobby_crystal_miner",
    "elemental_synergy_controller",
    "in_island_shop",
]

existing_labels = set()
existing_classes = set()
for act in unreal.EditorLevelLibrary.get_all_level_actors():
    try:
        existing_labels.add(act.get_actor_label().lower())
        existing_classes.add(act.get_class().get_name().lower())
    except Exception:
        pass

spawned = 0
for idx, vname in enumerate(VERSE_NAMES):
    if any(vname in c for c in existing_classes):
        p(f"VERSE_ALREADY_IN_LEVEL|{vname}")
        continue
    found_obj = None
    # Search es_assets for matching name
    for a in (es_assets if 'es_assets' in dir() else []):
        if vname.lower() in a.lower():
            obj = unreal.EditorAssetLibrary.load_asset(a)
            if obj:
                found_obj = obj
                p(f"VERSE_ASSET_LOADED|{vname}|{a}|{type(obj)}")
                break
    if found_obj is None:
        # Try direct class paths
        for cp in [
            f"/ElementalSanctum/CreativeDevices/{vname}.{vname}_C",
            f"/ElementalSanctum/{vname}.{vname}_C",
            f"/{vname}.{vname}_C",
        ]:
            try:
                c = unreal.load_class(None, cp)
                if c:
                    found_obj = c
                    p(f"VERSE_CLASS_LOADED|{vname}|{cp}")
                    break
            except Exception:
                pass
    if found_obj is not None:
        loc = unreal.Vector(float(-300 + idx * 120), -300.0, 100.0)
        rot = unreal.Rotator(0.0, 0.0, 0.0)
        act = None
        try:
            act = unreal.EditorLevelLibrary.spawn_actor_from_object(found_obj, loc, rot)
        except Exception as e1:
            try:
                act = unreal.EditorLevelLibrary.spawn_actor_from_class(found_obj, loc, rot)
            except Exception as e2:
                p(f"VERSE_SPAWN_FAIL|{vname}|{e1}|{e2}")
        if act:
            act.set_actor_label("ES_Verse_" + vname)
            spawned += 1
            p(f"VERSE_SPAWNED_OK|{vname}|{act.get_class().get_path_name()}")

p(f"VERSE_TOTAL_SPAWNED={spawned}")
if spawned > 0:
    unreal.EditorLevelLibrary.save_current_level()
    p("LEVEL_SAVED_AFTER_VERSE_SPAWN")

with open(r"C:\Users\user\es_probe.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
p("PROBE_DONE")
