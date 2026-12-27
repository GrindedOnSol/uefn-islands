import traceback
import unreal

OUT = []
CAT = []

def log(msg):
    OUT.append(msg)

try:
    ar = unreal.AssetRegistryHelpers.get_asset_registry()
    flt = unreal.ARFilter(package_paths=['/Game/Creative/Devices'], recursive_paths=True)
    assets = ar.get_assets(flt)
    keywords = [
        'Button', 'Teleporter', 'Spawner', 'Guard', 'Creature', 'Barrier',
        'ItemGranter', 'Item_Granter', 'Trigger', 'HUD', 'Popup', 'Dialog',
        'Damage', 'Movement', 'Modulator', 'VFX', 'Audio', 'Mutator', 'Beacon',
        'Billboard', 'Timer', 'Accolade', 'Elimination', 'Cinema', 'Sequencer'
    ]
    seen = set()
    for a in assets:
        p = str(a.package_name)
        n = str(a.asset_name)
        if not n.startswith('BP_') and 'Device' not in n and 'CRD' not in p:
            continue
        if any(k.lower() in p.lower() or k.lower() in n.lower() for k in keywords):
            entry = f"{p}.{n}"
            if entry not in seen:
                seen.add(entry)
                CAT.append(entry)
    CAT.sort()
    with open(r'C:\Users\user\uefn_device_catalog.txt', 'w', encoding='utf-8') as f:
        f.write('\n'.join(CAT))
    log(f"CATALOG_COUNT|{len(CAT)}")

    sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    actors = sub.get_all_level_actors()
    existing = {a.get_actor_label(): a for a in actors}
    log(f"INITIAL_ACTORS|{len(actors)}")

    spawns = sorted(
        [a for a in actors if 'Spawner' in a.get_class().get_path_name() and 'Player' in a.get_class().get_path_name()],
        key=lambda a: a.get_actor_label()
    )
    spawner_cls = spawns[0].get_class() if spawns else None
    log(f"SPAWNER_CLS|{spawner_cls.get_path_name() if spawner_cls else 'NONE'}")

    btn_asset = unreal.load_asset('/Game/Creative/Devices/Button/BP_Creative_Button')
    tel_asset = unreal.load_asset('/Game/Creative/Devices/Teleporter/BP_Creative_Device_Teleporter')
    log(f"BTN_LOADED|{btn_asset is not None}|TEL_LOADED|{tel_asset is not None}")

    def spawn_from_cls(cls, label, loc):
        if label in existing:
            log(f"EXISTS|{label}")
            return
        if cls is None:
            log(f"MISSING_CLS|{label}")
            return
        a = sub.spawn_actor_from_class(cls, unreal.Vector(*loc))
        if a:
            a.set_actor_label(label)
            existing[label] = a
            log(f"PLACED|{label}|{loc}")
        else:
            log(f"FAILED|{label}")

    def spawn_from_obj(obj, label, loc):
        if label in existing:
            log(f"EXISTS|{label}")
            return
        if obj is None:
            log(f"MISSING_OBJ|{label}")
            return
        a = sub.spawn_actor_from_object(obj, unreal.Vector(*loc))
        if a:
            a.set_actor_label(label)
            existing[label] = a
            log(f"PLACED|{label}|{loc}")
        else:
            log(f"FAILED|{label}")

    with unreal.ScopedEditorTransaction('Assemble Elemental Sanctum Hub'):
        spawn_from_cls(spawner_cls, 'Player 3 Spawn Pad', (0.0, 1000.0, 384.0))
        spawn_from_cls(spawner_cls, 'Player 4 Spawn Pad', (-500.0, 1000.0, 384.0))

        booths = [
            ('Booth_Damage', (-1000.0, -1000.0, 384.0)),
            ('Booth_Health', (-600.0, -1000.0, 384.0)),
            ('Booth_Shield', (-200.0, -1000.0, 384.0)),
            ('Booth_Speed', (200.0, -1000.0, 384.0)),
            ('Booth_Synergy', (600.0, -1000.0, 384.0)),
            ('Booth_Revival', (1000.0, -1000.0, 384.0)),
            ('DailyRewards_Claim', (1800.0, 0.0, 384.0)),
            ('Portal_BeginRun', (0.0, 1600.0, 384.0)),
        ]
        for lab, loc in booths:
            spawn_from_obj(btn_asset, lab, loc)

        portals = [
            ('Portal_Fire', (-900.0, 1000.0, 384.0)),
            ('Portal_Water', (-300.0, 1000.0, 384.0)),
            ('Portal_Earth', (300.0, 1000.0, 384.0)),
            ('Portal_Air', (900.0, 1000.0, 384.0)),
        ]
        for lab, loc in portals:
            spawn_from_obj(tel_asset, lab, loc)

    log(f"FINAL_ACTORS|{len(sub.get_all_level_actors())}")
except Exception:
    log("EXCEPTION:\n" + traceback.format_exc())

with open(r'C:\Users\user\uefn_assemble_report.txt', 'w', encoding='utf-8') as f:
    f.write('\n'.join(OUT))
print("DONE_ASSEMBLE")
