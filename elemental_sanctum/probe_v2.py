import unreal, os

out = []
ar = unreal.AssetRegistryHelpers.get_asset_registry()

# 1. Top-level mount points in AssetRegistry
try:
    roots = ar.get_sub_paths("/", False)
    out.append(f"ROOTS({len(roots)}): " + ", ".join(str(r) for r in roots[:40]))
except Exception as e:
    out.append(f"ROOTS_ERR: {e}")

# 2. Sub-paths of any root that looks like ElementalSanctum or _Verse or Game
for r in ["/ElementalSanctum", "/_Verse", "/Game"]:
    try:
        sp = ar.get_sub_paths(r, False)
        out.append(f"SUB({r})({len(sp)}): " + ", ".join(str(x) for x in sp[:30]))
    except Exception as e:
        out.append(f"SUB_ERR({r}): {e}")

# 3. Search ALL assets for our Verse device names + barrier/creature/vfx devices
try:
    all_assets = ar.get_all_assets()
    out.append(f"TOTAL_AR_ASSETS={len(all_assets)}")
    verse_hits = []
    barrier_hits = []
    creature_hits = []
    vfx_hits = []
    for a in all_assets:
        pkg = str(a.package_name)
        name = str(a.asset_name)
        cls = str(a.asset_class_path.asset_name) if hasattr(a, "asset_class_path") else str(getattr(a, "asset_class", ""))
        low = (pkg + "/" + name).lower()
        if any(k in low for k in ["elemental_roguelike", "in_island_shop", "code_terminal_keypad", "daily_rewards_device", "hub_lounge_cinema", "lobby_crystal_miner", "elemental_synergy", "elementalsanctum"]):
            verse_hits.append(f"V|{cls}|{pkg}.{name}")
        if "creativedevices" in low or "/crd_" in low or "device_" in low:
            if "barrier" in low:
                barrier_hits.append(f"B|{cls}|{pkg}.{name}")
            elif "creature" in low or "fiend" in low or "spawner" in low and ("monster" in low or "zombie" in low or "guard" in low or "wildlife" in low):
                creature_hits.append(f"C|{cls}|{pkg}.{name}")
            elif "vfx" in low or "particle" in low:
                vfx_hits.append(f"X|{cls}|{pkg}.{name}")
    out.append(f"VERSE_HITS={len(verse_hits)}")
    out.extend(verse_hits[:30])
    out.append(f"BARRIER_HITS={len(barrier_hits)}")
    out.extend(barrier_hits[:20])
    out.append(f"CREATURE_HITS={len(creature_hits)}")
    out.extend(creature_hits[:25])
    out.append(f"VFX_HITS={len(vfx_hits)}")
    out.extend(vfx_hits[:25])
except Exception as e:
    out.append(f"ALL_ASSETS_ERR: {e}")

# 4. Also check unreal.load_class with UEFN VNI paths!
for p in [
    "/ElementalSanctum/_Verse/VNI/ElementalSanctum.elemental_roguelike_manager",
    "/ElementalSanctum/_Verse/VNI/ElementalSanctum.in_island_shop",
    "/ElementalSanctum/_Verse/VNI/ElementalSanctum.code_terminal_keypad",
    "/ElementalSanctum/_Verse/VNI/ElementalSanctum.daily_rewards_device",
    "/ElementalSanctum/_Verse/VNI/ElementalSanctum.hub_lounge_cinema",
    "/ElementalSanctum/_Verse/VNI/ElementalSanctum.lobby_crystal_miner",
    "/ElementalSanctum/_Verse/VNI/ElementalSanctum.elemental_synergy_controller",
]:
    try:
        c = unreal.load_class(None, p)
        out.append(f"VNI_LOAD|{p}|{c}")
    except Exception as e:
        out.append(f"VNI_ERR|{p}|{e}")

with open(r"C:\Users\user\es_probe_v2.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(out) + "\n")
unreal.log(f"PROBE_V2_DONE lines={len(out)}")
