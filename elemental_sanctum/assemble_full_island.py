r"""
Elemental Sanctum Release 2 - full island assembly for the UEFN editor (Python).

Run inside UEFN: Tools > Execute Python Script, or from the Python console:
    exec(open(r"C:\Users\user\assemble_full_island.py").read())

What it does
- Reads C:\Users\user\uefn_crd_catalog.txt (falls back to uefn_device_catalog.txt,
  then to a live asset-registry scan) and resolves every Creative device class
  from the /CRD_* plugin paths, with fallback matching.
- Reads the actors already in the level. Anything already placed (including the
  earlier hub labels such as "Player 3 Spawn Pad", "Booth_Damage", "Portal_Fire")
  is reused, never duplicated. Running it twice places nothing new.
- Places the Sanctum Hub (4 player spawn pads, Begin Run, 4 elemental portal
  buttons, 6 Havoc Hotel-style upgrade booths with +1 / +5 / Max buttons and
  billboards, legacy track buttons, shared bulk-buy kiosk, starter weapon
  granters, downed / elimination / HUD / purchase feedback devices), the
  walk-in Daily Rewards Treasure Room, the Sanctum Cinema lounge, the mineable
  crystal, the 0-9 Numeric Keypad Code Terminal, the 4 Elemental Wing Arenas
  (Earth/Stone, Water/Tide, Fire/Ember, Air/Gale) and the Grand Boss Arena,
  all inside one unreal.ScopedEditorTransaction.
- Finds the placed Verse devices (elemental_roguelike_manager, code_terminal_keypad,
  daily_rewards_device, hub_lounge_cinema, lobby_crystal_miner,
  elemental_synergy_controller, in_island_shop) and fills every empty @editable
  device property that UEFN exposes to Python. Properties that already hold a
  value are kept.
- Writes C:\Users\user\es_full_assembly_report.txt.

Units are centimetres. Arena floors are placed at the height of the existing
player spawn pads. Geometry (floors, walls, arches, stairs) is not created here;
devices are laid out with generous walkable spacing so the architecture can be
built around them.
"""
import unreal

# ---------------------------------------------------------------------------
# Shared engine (catalog resolution, idempotent placement, Verse auto-wiring)
# ---------------------------------------------------------------------------
import os
import re
import traceback

CATALOG_PATH = r"C:\Users\user\uefn_crd_catalog.txt"
FALLBACK_CATALOGS = [r"C:\Users\user\uefn_device_catalog.txt"]

OUT = []


def log(msg):
    OUT.append(str(msg))
    try:
        print(str(msg))
    except Exception:
        pass


def norm(s):
    return re.sub(r"[^a-z0-9]", "", str(s).lower())


def snake(name):
    s = re.sub(r"(.)([A-Z][a-z]+)", r"\1_\2", name)
    s = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", s)
    return s.lower()


# kind -> dict(plugin=[...], include=[...], exclude=[...], verse=[...])
# plugin: preferred /CRD_<plugin> folder tokens. include: tokens that must all
# appear in the normalized path. verse: Verse device class names that can host it.
DEVICE_KINDS = {
    "player_spawner": dict(plugin=["playerspawn", "playerspawner"], include=["spawn"], any_of=["player"], exclude=["creature", "guard", "npc", "vehicle", "wildlife"]),
    "button": dict(plugin=["button"], include=["button"], exclude=["conditional", "input"]),
    "conditional_button": dict(plugin=["conditionalbutton"], include=["conditional", "button"], exclude=[]),
    "teleporter": dict(plugin=["teleporter"], include=["teleport"], exclude=["rift", "wormhole"]),
    "creature_spawner": dict(plugin=["creaturespawner", "demonspawner"], include=["spawner"], any_of=["creature", "demon"], exclude=["manager", "placer", "guard", "npc", "player"]),
    "guard_spawner": dict(plugin=["guardspawner", "character"], include=["spawner"], any_of=["guard", "character"], exclude=["manager", "creature", "player", "npc"]),
    "npc_spawner": dict(plugin=["npcspawner"], include=["npc", "spawner"], exclude=["manager"]),
    "creature_manager": dict(plugin=["creaturemanager", "demonmanager"], include=["manager"], any_of=["creature", "demon"], exclude=["elimination", "score"]),
    "barrier": dict(plugin=["barrier"], include=["barrier"], exclude=[]),
    "item_granter": dict(plugin=["itemgranter"], include=["granter"], exclude=[]),
    "item_spawner": dict(plugin=["itemspawner"], include=["item", "spawner"], exclude=["granter"]),
    "item_remover": dict(plugin=["itemremover"], include=["remover"], exclude=[]),
    "trigger": dict(plugin=["trigger"], include=["trigger"], exclude=["input", "volume", "attribute"]),
    "input_trigger": dict(plugin=["inputtrigger"], include=["input", "trigger"], exclude=[]),
    "hud_message": dict(plugin=["hudmessage"], include=["hud", "message"], exclude=["controller"]),
    "popup_dialog": dict(plugin=["popupdialog", "popup"], include=["popup"], exclude=[]),
    "damage_amplifier": dict(plugin=["damageamplifier", "powerup"], include=["damage", "amplifier"], exclude=[]),
    "movement_modulator": dict(plugin=["movementmodulator"], include=["modulator"], exclude=[]),
    "vfx_spawner": dict(plugin=["vfxspawner", "vfx"], include=["vfx"], exclude=[]),
    "billboard": dict(plugin=["billboard"], include=["billboard"], exclude=[]),
    "audio_player": dict(plugin=["audioplayer"], include=["audio"], exclude=[]),
    "mutator_zone": dict(plugin=["mutatorzone"], include=["mutator", "zone"], exclude=[]),
    "down_but_not_out": dict(plugin=["downbutnotout", "dbno"], include=[], any_of=["downbutnotout", "dbno"], exclude=[]),
    "elimination_manager": dict(plugin=["eliminationmanager"], include=["elimination"], exclude=[]),
    "chair": dict(plugin=["chair", "seat"], include=[], any_of=["chair", "seat"], exclude=[]),
    "cinematic_sequence": dict(plugin=["cinematicsequence", "cinematic"], include=["cinematic"], exclude=[]),
    "prop_manipulator": dict(plugin=["propmanipulator"], include=["prop", "manipulator"], exclude=[]),
    "score_manager": dict(plugin=["scoremanager"], include=["score", "manager"], exclude=[]),
    "accolades": dict(plugin=["accolade"], include=["accolade"], exclude=[]),
    "tracker": dict(plugin=["tracker"], include=["tracker"], exclude=[]),
    "vending_machine": dict(plugin=["vendingmachine", "vending"], include=["vending"], exclude=[]),
    "advanced_storm_controller": dict(plugin=["advancedstormcontroller"], include=["storm", "controller"], exclude=["beacon", "basic"]),
    "advanced_storm_beacon": dict(plugin=["advancedstormcontrollerbeacon", "stormbeacon"], include=["beacon"], exclude=[]),
    "basic_storm_controller": dict(plugin=["basicstormcontroller"], include=["storm", "controller"], exclude=["beacon", "advanced"]),
    "player_movement_settings": dict(plugin=["playermovementsettings", "movementsettings"], include=["movement", "settings"], exclude=["modulator"]),
}

# Extra fallbacks when the preferred kind is absent from the catalog.
KIND_FALLBACKS = {
    "creature_spawner": ["guard_spawner"],
    "guard_spawner": ["creature_spawner"],
    "npc_spawner": ["guard_spawner", "creature_spawner"],
    "conditional_button": ["button"],
    "item_spawner": ["item_granter"],
}


class Catalog(object):
    def __init__(self, unreal):
        self.unreal = unreal
        self.paths = []
        self.source = "none"
        self.resolved = {}
        self._load()

    def _load(self):
        for p in [CATALOG_PATH] + FALLBACK_CATALOGS:
            try:
                if os.path.exists(p):
                    with open(p, "r", encoding="utf-8", errors="ignore") as f:
                        lines = [ln.strip().strip('"').strip("'") for ln in f.read().splitlines()]
                    lines = [ln for ln in lines if ln.startswith("/")]
                    if lines:
                        self.paths = lines
                        self.source = p
                        break
            except Exception as e:
                log("CATALOG_READ_ERROR|%s|%s" % (p, e))
        if not self.paths:
            # Catalog file missing: scan the asset registry directly.
            try:
                ar = self.unreal.AssetRegistryHelpers.get_asset_registry()
                found = set()
                bps = []
                for cls_name in ("Blueprint", "BlueprintGeneratedClass"):
                    try:
                        bps.extend(ar.get_assets_by_class(self.unreal.TopLevelAssetPath("/Script/Engine", cls_name), True))
                    except Exception:
                        pass
                if not bps:
                    bps = ar.get_all_assets()
                for a in bps:
                    pkg = str(a.package_name)
                    an = str(a.asset_name)
                    if (
                        pkg.startswith("/CRD_")
                        or "/Creative/Devices/" in pkg
                        or "/CreativeCoreDevices/" in pkg
                        or "/Items/Traps/Blueprints/" in pkg
                        or "Device_" in an
                        or "CP_Device_" in an
                    ):
                        suffix = "" if an.endswith("_C") else "_C"
                        found.add("%s.%s%s" % (pkg, an, suffix))
                self.paths = sorted(found)
                self.source = "asset_registry_scan"
            except Exception as e:
                log("CATALOG_SCAN_ERROR|%s" % e)
        log("CATALOG_SOURCE|%s|ENTRIES|%d" % (self.source, len(self.paths)))

    def _score(self, kind, path):
        spec = DEVICE_KINDS[kind]
        low = path.lower()
        n = norm(path)
        plugin = low.split("/")[1] if low.startswith("/") and low.count("/") >= 2 else ""
        plugin_n = norm(plugin)
        asset = norm(path.split(".")[-1] if "." in path else path.split("/")[-1])
        for ex in spec.get("exclude", []):
            if ex in asset:
                return -1
        inc = spec.get("include", [])
        if not all(tok in n for tok in inc):
            return -1
        any_of = spec.get("any_of")
        if any_of and not any(tok in n for tok in any_of):
            return -1
        score = 0
        for i, tok in enumerate(spec.get("plugin", [])):
            if plugin_n == "crd" + tok or plugin_n == tok:
                score += 100 - i
                break
            if tok in plugin_n:
                score += 60 - i
                break
        if any(tok in asset for tok in spec.get("plugin", [])) or all(tok in asset for tok in inc):
            score += 20
        if asset.startswith("bp") or "device" in asset:
            score += 5
        if low.endswith("_c"):
            score += 2
        # Prefer the plain device over variants (e.g. "Button" over "ButtonGroup").
        score -= max(0, len(asset) - 24) * 0.1
        return score

    def candidates(self, kind):
        scored = []
        for p in self.paths:
            s = self._score(kind, p)
            if s >= 0:
                scored.append((s, p))
        scored.sort(key=lambda t: (-t[0], len(t[1]), t[1]))
        return [p for _, p in scored]

    def _is_actor_class(self, cls):
        u = self.unreal
        try:
            if cls is None:
                return False
            actor_cls = u.Actor.static_class()
            if hasattr(cls, "is_child_of"):
                return bool(cls.is_child_of(actor_cls))
            return issubclass(cls, u.Actor)
        except Exception:
            return True

    def _load_spawnable(self, path):
        u = self.unreal
        base = path[:-2] if path.endswith("_C") else path
        # Skip obvious non-device assets (materials, textures, widgets, icons, meshes, niagara)
        low = base.lower()
        bname = low.split(".")[-1].split("/")[-1]
        for bad_dir in ("/materials/", "/textures/", "/ui/", "/icons/", "/meshes/", "/fx/", "niagara"):
            if bad_dir in low:
                return None
        for bad_pfx in ("mi_", "m_", "t_", "s_", "wbp_", "ns_"):
            if bname.startswith(bad_pfx):
                return None
        # Generated class first.
        for cp in [path if path.endswith("_C") else path + "_C", path]:
            try:
                c = u.load_class(None, cp)
                if c and self._is_actor_class(c):
                    return ("class", c, cp)
            except Exception:
                pass
        try:
            obj = u.load_asset(base)
            if obj:
                try:
                    gc = obj.generated_class()
                    if gc and self._is_actor_class(gc):
                        return ("class", gc, base)
                except Exception:
                    pass
        except Exception:
            pass
        return None

    def resolve(self, kind):
        if kind in self.resolved:
            return self.resolved[kind]
        result = None
        tried = []
        for k in [kind] + KIND_FALLBACKS.get(kind, []):
            for p in self.candidates(k)[:40]:
                tried.append(p)
                r = self._load_spawnable(p)
                if r:
                    result = dict(kind=kind, matched_kind=k, mode=r[0], handle=r[1], path=r[2])
                    break
            if result:
                break
        if result:
            log("RESOLVED|%s|%s|via=%s%s" % (kind, result["path"], result["matched_kind"], "" if result["matched_kind"] == kind else " (fallback)"))
        else:
            log("UNRESOLVED|%s|tried=%s" % (kind, ";".join(tried[:6]) or "no catalog candidates"))
        self.resolved[kind] = result
        return result


class Placer(object):
    def __init__(self, unreal, catalog, prefix):
        self.u = unreal
        self.cat = catalog
        self.prefix = prefix
        self.sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
        self.by_label = {}
        self.actors = []
        self.placed = []
        self.reused = []
        self.failed = []
        self.floor_z = 0.0
        self.refresh()

    def refresh(self):
        self.actors = list(self.sub.get_all_level_actors())
        self.by_label = {}
        for a in self.actors:
            try:
                self.by_label.setdefault(a.get_actor_label(), a)
            except Exception:
                pass

    def label_index(self):
        idx = {}
        for lab, a in self.by_label.items():
            idx.setdefault(norm(lab), a)
        return idx

    def detect_floor(self):
        zs = []
        for a in self.actors:
            try:
                cp = a.get_class().get_path_name().lower()
                lab = a.get_actor_label().lower()
                if ("playerspawn" in norm(cp)) or ("spawn pad" in lab) or ("player spawn" in lab):
                    zs.append(a.get_actor_location().z)
            except Exception:
                pass
        if zs:
            zs.sort()
            self.floor_z = float(zs[len(zs) // 2])
            log("FLOOR_Z|%.1f|from %d player spawn pads" % (self.floor_z, len(zs)))
        else:
            self.floor_z = 0.0
            log("FLOOR_Z|0.0|no player spawn pads found, using Z=0")
        return self.floor_z

    def find_existing(self, labels):
        idx = self.label_index()
        for lab in labels:
            if lab in self.by_label:
                return self.by_label[lab], lab
            a = idx.get(norm(lab))
            if a is not None:
                return a, lab
        return None, None

    def place(self, kind, label, xyz, yaw=0.0, aliases=(), dz=0.0):
        existing, matched = self.find_existing([label] + list(aliases))
        if existing is not None:
            self.reused.append((label, matched, kind))
            log("EXISTS|%s|matched=%s|%s" % (label, matched, kind))
            return existing
        res = self.cat.resolve(kind)
        if not res:
            self.failed.append((label, kind, "no class"))
            log("MISSING_CLASS|%s|%s" % (label, kind))
            return None
        loc = self.u.Vector(float(xyz[0]), float(xyz[1]), float(xyz[2]) + float(dz))
        rot = self.u.Rotator(0.0, 0.0, float(yaw))
        actor = None
        try:
            if res["mode"] == "class":
                actor = self.sub.spawn_actor_from_class(res["handle"], loc, rot)
            else:
                actor = self.sub.spawn_actor_from_object(res["handle"], loc, rot)
        except Exception as e:
            log("SPAWN_ERROR|%s|%s" % (label, e))
        if actor:
            actor.set_actor_label(label)
            try:
                actor.set_folder_path(self.prefix)
            except Exception:
                pass
            self.by_label[label] = actor
            self.actors.append(actor)
            self.placed.append((label, kind, (loc.x, loc.y, loc.z)))
            log("PLACED|%s|%s|%s|(%.0f, %.0f, %.0f)" % (label, kind, res["path"], loc.x, loc.y, loc.z))
        else:
            self.failed.append((label, kind, "spawn returned None"))
            log("FAILED|%s|%s" % (label, kind))
        return actor

    def existing_of_kind(self, kind):
        out = []
        for a in self.actors:
            try:
                cp = a.get_class().get_path_name()
            except Exception:
                continue
            if self.cat._score(kind, cp) >= 0:
                out.append(a)
        return out

    def find_verse_device(self, class_names, label_hints=()):
        wanted = [norm(c) for c in class_names]
        hints = [norm(h) for h in label_hints]
        best = None
        for a in self.actors:
            try:
                cp = norm(a.get_class().get_path_name())
                lab = norm(a.get_actor_label())
            except Exception:
                continue
            for w in wanted:
                if w and (w in cp):
                    return a
            if best is None:
                for h in hints:
                    if h and lab == h:
                        best = a
        return best


def _is_empty_ref(v):
    if v is None:
        return True
    try:
        lab = v.get_actor_label()
        return False if lab else False
    except Exception:
        return False


class Wirer(object):
    def __init__(self, placer):
        self.p = placer
        self.wired = []
        self.kept = []
        self.manual = []
        self.missing_devices = []

    def _targets(self, actor):
        t = [actor]
        try:
            for c in actor.get_components_by_class(self.p.u.ActorComponent):
                t.append(c)
        except Exception:
            pass
        return t

    def _get(self, obj, names):
        for n in names:
            try:
                return n, obj.get_editor_property(n)
            except Exception:
                continue
        return None, None

    def wire(self, verse_actor, verse_name, prop, value, note=""):
        """value: actor or list of actors. Only fills empty properties."""
        if isinstance(value, (list, tuple)):
            vals = [v for v in value if v is not None]
            if not vals or len(vals) != len(value):
                self.manual.append((verse_name, prop, "one or more target actors were not placed"))
                log("MANUAL|%s.%s|target actor missing" % (verse_name, prop))
                return False
        else:
            if value is None:
                self.manual.append((verse_name, prop, "target actor was not placed"))
                log("MANUAL|%s.%s|target actor missing" % (verse_name, prop))
                return False
            vals = value
        if verse_actor is None:
            self.manual.append((verse_name, prop, "Verse device not placed in level"))
            return False
        names = [prop, snake(prop), prop[0].lower() + prop[1:]]
        for obj in self._targets(verse_actor):
            pname, cur = self._get(obj, names)
            if pname is None:
                continue
            is_array = isinstance(vals, list)
            if is_array:
                try:
                    cur_len = len(cur) if cur is not None else 0
                except Exception:
                    cur_len = 0
                if cur_len > 0:
                    self.kept.append((verse_name, prop, "already has %d entries" % cur_len))
                    log("KEPT|%s.%s|already wired (%d entries)" % (verse_name, prop, cur_len))
                    return True
            else:
                if cur is not None and not _is_empty_ref(cur):
                    try:
                        same = cur == vals
                    except Exception:
                        same = False
                    self.kept.append((verse_name, prop, "already set" + (" (same)" if same else "")))
                    log("KEPT|%s.%s|already wired" % (verse_name, prop))
                    return True
            try:
                obj.set_editor_property(pname, vals)
                self.wired.append((verse_name, prop, note))
                log("WIRED|%s.%s|%s" % (verse_name, prop, note))
                return True
            except Exception as e:
                self.manual.append((verse_name, prop, "set_editor_property failed: %s" % e))
                log("MANUAL|%s.%s|set failed: %s" % (verse_name, prop, e))
                return False
        self.manual.append((verse_name, prop, "property not exposed to Python"))
        log("MANUAL|%s.%s|property not exposed to Python; wire in Details panel%s" % (verse_name, prop, (" - " + note) if note else ""))
        return False


def describe(a):
    try:
        return a.get_actor_label()
    except Exception:
        return str(a)

REPORT_PATH = r"C:\Users\user\es_full_assembly_report.txt"
PREFIX = "ElementalSanctum"

# Arena centres relative to the hub centre (cm). 250 m out, 120 m arenas.
ARENA_OFFSET = 25000.0
WINGS = [
    # index, key, display, centre offset (dx, dy)
    (0, "Earth", "Earth / Stone Wing", (ARENA_OFFSET, 0.0)),
    (1, "Water", "Water / Tide Wing", (-ARENA_OFFSET, 0.0)),
    (2, "Fire", "Fire / Ember Wing", (0.0, ARENA_OFFSET)),
    (3, "Air", "Air / Gale Wing", (0.0, -ARENA_OFFSET)),
]
BOOTH_ORDER = [
    # bulk index, key, +1 editable, earlier hub label
    (0, "Shield", "BuyShieldButton", "Booth_Shield"),
    (1, "Synergy", "BuySynergyButton", "Booth_Synergy"),
    (2, "Damage", "BuyDamageButton", "Booth_Damage"),
    (3, "Speed", "BuySpeedButton", "Booth_Speed"),
    (4, "Health", "BuyHPButton", "Booth_Health"),
    (5, "Revival", "BuyRevivalButton", "Booth_Revival"),
]


def hub_center(placer):
    pads = placer.existing_of_kind("player_spawner")
    if pads:
        xs = [a.get_actor_location().x for a in pads]
        ys = [a.get_actor_location().y for a in pads]
        cx, cy = sum(xs) / len(xs), sum(ys) / len(ys)
        log("HUB_CENTER|(%.0f, %.0f)|from %d existing player spawn pads" % (cx, cy, len(pads)))
        return cx, cy
    log("HUB_CENTER|(0, 0)|no player spawn pads found")
    return 0.0, 0.0


def build(placer):
    A = {}
    z = placer.detect_floor()
    hx, hy = hub_center(placer)

    def P(x, y, zz=0.0):
        return (hx + x, hy + y, z + zz)

    # ---- Player spawn pads (4) -------------------------------------------
    pads = []
    existing_pads = sorted(placer.existing_of_kind("player_spawner"), key=describe)
    pad_slots = [(-750.0, 1500.0), (-250.0, 1500.0), (250.0, 1500.0), (750.0, 1500.0)]
    for i in range(4):
        label = "ES_PlayerSpawn_%d" % (i + 1)
        aliases = ["Player %d Spawn Pad" % (i + 1), "Player Spawn Pad %d" % (i + 1)]
        found, _ = placer.find_existing([label] + aliases)
        if found is None and i < len(existing_pads):
            # Reuse an unlabelled / differently labelled pad already in the level.
            cand = existing_pads[i]
            if cand not in pads:
                pads.append(cand)
                placer.reused.append((label, describe(cand), "player_spawner"))
                log("EXISTS|%s|matched existing pad '%s'" % (label, describe(cand)))
                continue
        pads.append(placer.place("player_spawner", label, P(*pad_slots[i]), yaw=-90.0, aliases=aliases))
    A["PlayerSpawners"] = pads

    # ---- Hub start + elemental portal buttons ------------------------------
    A["HubTeleporter"] = placer.place("teleporter", "ES_HubTeleporter", P(0.0, 1100.0))
    A["StartRunButton"] = placer.place("button", "ES_StartRunButton", P(0.0, 0.0), aliases=["Portal_BeginRun", "Begin Run"])
    portal_pos = {"Earth": (1900.0, 0.0, 180.0), "Water": (-1900.0, 0.0, 0.0), "Fire": (0.0, 2300.0, -90.0), "Air": (0.0, -2300.0, 90.0)}
    for key, (x, y, yaw) in portal_pos.items():
        A[key + "PortalButton"] = placer.place("button", "ES_%sPortalButton" % key, P(x, y), yaw=yaw)
        # Earlier pass placed teleporters named Portal_Fire etc. Leave them; just report.
        old, _ = placer.find_existing(["Portal_%s" % key])
        if old is not None:
            log("NOTE|Portal_%s exists from the earlier hub pass; the Verse field %sPortalButton needs a Button, placed as ES_%sPortalButton" % (key, key, key))

    # ---- Six upgrade booths ------------------------------------------------
    five, maxb, boards = [], [], []
    for idx, key, field, old in BOOTH_ORDER:
        x = -2500.0 + idx * 1000.0
        y = -1500.0
        A[field] = placer.place("button", "ES_%s" % field, P(x, y), yaw=90.0, aliases=[old])
        five.append(placer.place("button", "ES_BulkFive_%d_%s" % (idx, key), P(x - 250.0, y - 200.0), yaw=90.0))
        maxb.append(placer.place("button", "ES_BulkMax_%d_%s" % (idx, key), P(x + 250.0, y - 200.0), yaw=90.0))
        boards.append(placer.place("billboard", "ES_HubTableBillboard_%d_%s" % (idx, key), P(x, y - 350.0, 250.0), yaw=90.0))
    A["BulkBuyFiveButtons"] = five
    A["BulkBuyMaxButtons"] = maxb
    A["HubTableBillboards"] = boards
    # Shared bulk-buy kiosk (required fields; used when per-booth arrays are empty).
    A["BulkBuyFiveButton"] = placer.place("button", "ES_BulkBuyFiveButton_Shared", P(-300.0, -700.0), yaw=90.0)
    A["BulkBuyMaxButton"] = placer.place("button", "ES_BulkBuyMaxButton_Shared", P(300.0, -700.0), yaw=90.0)
    # Legacy tracks kept buyable as secondary buttons.
    A["BuyLuckButton"] = placer.place("button", "ES_BuyLuckButton_Legacy", P(3100.0, -1500.0), yaw=90.0)
    A["BuyShardMagnetButton"] = placer.place("button", "ES_BuyShardMagnetButton_Legacy", P(3500.0, -1500.0), yaw=90.0)
    A["BuySigilInsightButton"] = placer.place("button", "ES_BuySigilInsightButton_Legacy", P(3900.0, -1500.0), yaw=90.0)
    A["PurchaseVFX"] = placer.place("vfx_spawner", "ES_PurchaseVFX", P(0.0, -1500.0, 100.0))
    A["PurchaseAudio"] = placer.place("audio_player", "ES_PurchaseAudio", P(0.0, -1700.0))
    A["DamageAmplifier"] = placer.place("damage_amplifier", "ES_DamageAmplifier", P(-600.0, -400.0))
    A["SpeedModulator"] = placer.place("movement_modulator", "ES_SpeedModulator", P(600.0, -400.0))
    starters = []
    for i, nm in enumerate(["EmberPike_2684", "GaleChakram_5319", "TideStaff_6621"]):
        starters.append(placer.place("item_granter", "ES_StarterWeaponGranter_%d_%s" % (i, nm), P(-1200.0 + i * 300.0, 600.0)))
    A["StarterWeaponGranters"] = starters
    A["DBNODevice"] = placer.place("down_but_not_out", "ES_DBNODevice", P(-1500.0, 600.0))
    A["WipeTrigger"] = placer.place("elimination_manager", "ES_WipeTrigger_EliminationManager", P(-1800.0, 600.0))
    A["StatusHUD"] = placer.place("hud_message", "ES_StatusHUD", P(1500.0, 600.0))
    A["MilestoneHUD"] = placer.place("hud_message", "ES_MilestoneHUD", P(1800.0, 600.0))
    # Optional shop buttons (shop is disabled for Release 2).
    A["OpenShopButton"] = placer.place("button", "ES_OpenShopButton", P(1200.0, 600.0))
    A["UseReviveButton"] = placer.place("button", "ES_UseReviveButton_SuperRevive", P(1500.0, 300.0))
    A["GaleBootsModulator"] = placer.place("movement_modulator", "ES_GaleBootsModulator", P(900.0, -400.0))
    A["ArmoryPassGranter"] = placer.place("item_granter", "ES_ArmoryPassGranter", P(-300.0, 600.0))

    # ---- Daily Rewards Treasure Room (west, walk-in) -----------------------
    dx0 = -4200.0
    A["ClaimZone"] = placer.place("mutator_zone", "ES_Daily_ClaimZone", P(dx0, 0.0))
    A["DailyRewardVFX"] = placer.place("vfx_spawner", "ES_Daily_RewardVFX", P(dx0, 0.0, 100.0))
    A["DailyRewardAudio"] = placer.place("audio_player", "ES_Daily_RewardAudio", P(dx0 - 300.0, 300.0))
    A["DailyStatusBillboard"] = placer.place("billboard", "ES_Daily_StatusBillboard", P(dx0 - 600.0, 0.0, 250.0), yaw=0.0)
    A["DailyRewardHUD"] = placer.place("hud_message", "ES_Daily_RewardHUD", P(dx0 - 300.0, -300.0))
    old, _ = placer.find_existing(["DailyRewards_Claim"])
    if old is not None:
        log("NOTE|DailyRewards_Claim exists from the earlier hub pass (Button). The daily reward is walk-in via ES_Daily_ClaimZone (Mutator Zone); the Button is not wired.")

    # ---- Mineable crystal (hub centre-east) --------------------------------
    A["CrystalProps"] = placer.place("prop_manipulator", "ES_Crystal_PropManipulator", P(2600.0, 1400.0))
    A["HitVFX"] = placer.place("vfx_spawner", "ES_Crystal_HitVFX", P(2600.0, 1400.0, 120.0))
    A["ShatterVFX"] = placer.place("vfx_spawner", "ES_Crystal_ShatterVFX", P(2750.0, 1400.0, 120.0))
    A["HitAudio"] = placer.place("audio_player", "ES_Crystal_HitAudio", P(2450.0, 1550.0))
    A["ShatterAudio"] = placer.place("audio_player", "ES_Crystal_ShatterAudio", P(2750.0, 1550.0))
    A["CounterBillboard"] = placer.place("billboard", "ES_Crystal_CounterBillboard", P(2600.0, 1750.0, 250.0), yaw=-90.0)

    # ---- Sanctum Cinema + lounge (north-east) ------------------------------
    cx0, cy0 = 4200.0, 3200.0
    chairs = []
    for i in range(10):
        row, col = divmod(i, 5)
        chairs.append(placer.place("chair", "ES_Cinema_Chair_%d" % (i + 1), P(cx0 - 800.0 + col * 400.0, cy0 - 900.0 - row * 450.0), yaw=90.0))
    A["LoungeChairs"] = chairs
    clips = []
    for i, nm in enumerate(["BossPreviews", "Highlights", "CodesAndTips"]):
        clips.append(placer.place("cinematic_sequence", "ES_Cinema_Clip_%d_%s" % (i, nm), P(cx0 - 600.0 + i * 600.0, cy0 + 300.0)))
    A["CinemaClips"] = clips
    A["BossPreviewsButton"] = placer.place("button", "ES_Cinema_BossPreviewsButton", P(cx0 - 600.0, cy0 - 300.0), yaw=-90.0)
    A["HighlightsButton"] = placer.place("button", "ES_Cinema_HighlightsButton", P(cx0, cy0 - 300.0), yaw=-90.0)
    A["TipsButton"] = placer.place("button", "ES_Cinema_TipsButton", P(cx0 + 600.0, cy0 - 300.0), yaw=-90.0)
    A["NextClipButtons"] = [placer.place("button", "ES_Cinema_NextClipButton", P(cx0 + 1100.0, cy0 - 300.0), yaw=-90.0)]
    A["PreviousClipButtons"] = [placer.place("button", "ES_Cinema_PreviousClipButton", P(cx0 - 1100.0, cy0 - 300.0), yaw=-90.0)]
    A["NowShowingBillboard"] = placer.place("billboard", "ES_Cinema_NowShowingBillboard", P(cx0, cy0 + 300.0, 600.0), yaw=-90.0)
    A["TipBillboards"] = [placer.place("billboard", "ES_Cinema_TipBillboard_%d" % (i + 1), P(cx0 - 1500.0 if i == 0 else cx0 + 1500.0, cy0 + 300.0, 300.0), yaw=-90.0) for i in range(2)]
    A["EmotePedestalZone"] = placer.place("mutator_zone", "ES_Lounge_EmotePedestalZone", P(cx0, cy0 - 2400.0))
    A["EmotePedestalTriggers"] = [placer.place("trigger", "ES_Lounge_EmotePedestalTrigger", P(cx0, cy0 - 2400.0, 50.0))]
    A["PedestalBillboard"] = placer.place("billboard", "ES_Lounge_PedestalBillboard", P(cx0, cy0 - 2650.0, 250.0), yaw=90.0)
    A["LoungeAudio"] = placer.place("audio_player", "ES_Lounge_Audio", P(cx0 + 400.0, cy0 - 2400.0))
    A["EmoteBurstVFX"] = placer.place("vfx_spawner", "ES_Lounge_EmoteBurstVFX", P(cx0, cy0 - 2400.0, 150.0))
    A["EmoteChimeAudio"] = placer.place("audio_player", "ES_Lounge_EmoteChimeAudio", P(cx0 - 400.0, cy0 - 2400.0))
    A["SeatGlowVFX"] = placer.place("vfx_spawner", "ES_Lounge_SeatGlowVFX", P(cx0, cy0 - 1200.0, 50.0))

    # ---- 0-9 Numeric Keypad Code Terminal (south-east) ---------------------
    kx, ky = 4200.0, -3200.0
    A["TerminalButton"] = placer.place("button", "ES_Keypad_TerminalButton", P(kx, ky), yaw=135.0)
    plaques = []
    for i, room in enumerate([5, 10, 15, 20, 25]):
        plaques.append(placer.place("billboard", "ES_Keypad_MilestonePlaque_%d_Room%d" % (i, room), P(kx - 800.0 + i * 400.0, ky - 500.0, 250.0), yaw=90.0))
    A["MilestonePlaques"] = plaques
    A["SuccessAudio"] = placer.place("audio_player", "ES_Keypad_SuccessAudio", P(kx + 300.0, ky))
    A["SuccessVFX"] = placer.place("vfx_spawner", "ES_Keypad_SuccessVFX", P(kx, ky, 150.0))
    A["LockoutHUD"] = placer.place("hud_message", "ES_Keypad_LockoutHUD", P(kx - 300.0, ky))
    log("NOTE|The 0-9 numeric keypad itself is the Verse UI drawn by code_terminal_keypad; no digit button devices are needed.")

    # ---- Synergy feedback ---------------------------------------------------
    A["SynergyHUD"] = placer.place("hud_message", "ES_SynergyHUD", P(2100.0, 600.0))
    A["SynergyAudio"] = placer.place("audio_player", "ES_SynergyAudio", P(2400.0, 600.0))
    A["SynergyVFX"] = [placer.place("vfx_spawner", "ES_SynergyVFX_%d" % i, P(-2500.0 + i * 1000.0, -1900.0, 300.0)) for i in range(6)]

    # ---- Four Elemental Wing Arenas ----------------------------------------
    entrances, spawners, rewards = [], [], []
    for idx, key, disp, (ox, oy) in WINGS:
        # Face the entrance toward the hub.
        ax, ay = ox, oy
        entrances.append(placer.place("teleporter", "ES_Wing%d_%s_Entrance_WingArenaEntrances[%d]" % (idx, key, idx), P(ax + (3000.0 if ox < 0 else -3000.0 if ox > 0 else 0.0), ay + (3000.0 if oy < 0 else -3000.0 if oy > 0 else 0.0))))
        spawners.append(placer.place("creature_spawner", "ES_Wing%d_%s_CreatureSpawner_WingSpawners[%d]" % (idx, key, idx), P(ax, ay)))
        placer.place("guard_spawner", "ES_Wing%d_%s_GuardSpawner_A" % (idx, key), P(ax + 1800.0, ay + 1800.0))
        placer.place("guard_spawner", "ES_Wing%d_%s_GuardSpawner_B" % (idx, key), P(ax - 1800.0, ay - 1800.0))
        for b, (bx, by, byaw) in enumerate([(0.0, 5500.0, 0.0), (0.0, -5500.0, 0.0), (5500.0, 0.0, 90.0), (-5500.0, 0.0, 90.0)]):
            placer.place("barrier", "ES_Wing%d_%s_Barrier_%d" % (idx, key, b + 1), P(ax + bx, ay + by), yaw=byaw)
        rewards.append(placer.place("item_granter", "ES_Wing%d_%s_RoomRewardGranter" % (idx, key), P(ax + 1200.0, ay - 1200.0)))
        placer.place("item_spawner", "ES_Wing%d_%s_LootItemSpawner" % (idx, key), P(ax - 1200.0, ay + 1200.0))
        placer.place("vfx_spawner", "ES_Wing%d_%s_AmbientVFX" % (idx, key), P(ax, ay, 400.0))
        placer.place("billboard", "ES_Wing%d_%s_NameBillboard" % (idx, key), P(ax, ay + 2600.0, 400.0), yaw=-90.0)
    A["WingArenaEntrances"] = entrances
    A["WingSpawners"] = spawners

    # ---- Grand Boss Arena ---------------------------------------------------
    bx, by = ARENA_OFFSET, ARENA_OFFSET
    A["BossArenaEntrance"] = placer.place("teleporter", "ES_Boss_Entrance_BossArenaEntrance", P(bx - 3500.0, by - 3500.0))
    A["BossSpawner"] = placer.place("creature_spawner", "ES_Boss_BossSpawner", P(bx, by))
    A["BossAddSpawners"] = [placer.place("creature_spawner", "ES_Boss_AddSpawner_%d" % (i + 1), P(bx + ax, by + ay)) for i, (ax, ay) in enumerate([(2500.0, 2500.0), (-2500.0, 2500.0), (2500.0, -2500.0), (-2500.0, -2500.0)])]
    placer.place("guard_spawner", "ES_Boss_GuardSpawner", P(bx, by + 3000.0))
    A["EscapePortal"] = placer.place("teleporter", "ES_Boss_EscapePortal", P(bx + 3500.0, by + 3500.0))
    for b, (x, y, byaw) in enumerate([(0.0, 7000.0, 0.0), (0.0, -7000.0, 0.0), (7000.0, 0.0, 90.0), (-7000.0, 0.0, 90.0)]):
        placer.place("barrier", "ES_Boss_Barrier_%d" % (b + 1), P(bx + x, by + y), yaw=byaw)
    rewards.append(placer.place("item_granter", "ES_Boss_RoomRewardGranter", P(bx + 1500.0, by - 1500.0)))
    placer.place("vfx_spawner", "ES_Boss_AmbientVFX", P(bx, by, 600.0))
    placer.place("billboard", "ES_Boss_NameBillboard", P(bx, by + 3200.0, 500.0), yaw=-90.0)
    A["RoomRewardGranters"] = rewards
    return A


VERSE_DEVICES = {
    "elemental_roguelike_manager": ["elemental_roguelike_manager"],
    "code_terminal_keypad": ["code_terminal_keypad"],
    "daily_rewards_device": ["daily_rewards_device"],
    "hub_lounge_cinema": ["hub_lounge_cinema", "sanctum_cinema_device", "sanctum_cinema"],
    "lobby_crystal_miner": ["lobby_crystal_miner"],
    "elemental_synergy_controller": ["elemental_synergy_controller"],
    "in_island_shop": ["in_island_shop"],
}


def wire_all(placer, A):
    w = Wirer(placer)
    V = {}
    # Build a lookup of compiled Verse creative_device classes from AssetRegistry / Verse paths
    verse_classes = {}
    verse_debug = []
    try:
        ar = unreal.AssetRegistryHelpers.get_asset_registry()
        for ad in ar.get_all_assets():
            an = str(ad.asset_name)
            pn = str(ad.package_name)
            cls_n = str(ad.asset_class_path.asset_name) if hasattr(ad, "asset_class_path") else ""
            if cls_n != "VerseClass" and "Blueprint" not in cls_n:
                continue
            an_n = norm(an)
            for vname in VERSE_DEVICES.keys():
                if vname in verse_classes:
                    continue
                if norm(vname) == an_n:
                    try:
                        obj = ad.get_asset()
                        if obj:
                            if hasattr(obj, "generated_class") and obj.generated_class():
                                verse_classes[vname] = obj.generated_class()
                            else:
                                verse_classes[vname] = obj
                            verse_debug.append("AR_OK:%s=%s.%s" % (vname, pn, an))
                            break
                    except Exception as _ae:
                        verse_debug.append("AR_ERR:%s=%s" % (vname, _ae))
                    for cp in ("%s.%s" % (pn, an), "%s.%s_C" % (pn, an)):
                        try:
                            c = unreal.load_class(None, cp) or unreal.load_object(None, cp)
                            if c:
                                verse_classes[vname] = c
                                verse_debug.append("LOAD_OK:%s=%s" % (vname, cp))
                                break
                        except Exception:
                            pass
    except Exception as _ve:
        verse_debug.append("SCAN_ERR:%s" % _ve)
    # Direct GUID fallback for ElementalSanctum project mount
    for vname in VERSE_DEVICES.keys():
        if vname in verse_classes:
            continue
        cp = "/00e036ed-ac33-42d4-8fdc-f813c78103c3/_Verse.%s" % vname
        try:
            c = unreal.load_class(None, cp) or unreal.load_object(None, cp)
            if c:
                verse_classes[vname] = c
                verse_debug.append("GUID_OK:%s" % vname)
        except Exception as _ge:
            verse_debug.append("GUID_ERR:%s=%s" % (vname, _ge))

    # Also try direct Verse paths across all discovered project roots + /ElementalSanctum/_Verse.<name>
    roots = ["/ElementalSanctum", "/_Verse"]
    try:
        ar2 = unreal.AssetRegistryHelpers.get_asset_registry()
        for r in ar2.get_sub_paths("/", False):
            rs = str(r)
            if "elemental" in rs.lower() or "sanctum" in rs.lower() or "architect" in rs.lower():
                if rs not in roots:
                    roots.append(rs)
    except Exception:
        pass
    log("VERSE_SCAN_ROOTS|%s" % ",".join(roots))
    for vname in VERSE_DEVICES.keys():
        if vname in verse_classes:
            continue
        cands = []
        for rt in roots:
            cands.extend([
                "%s/_Verse.%s" % (rt, vname),
                "%s/_Verse/VNI/ElementalSanctum.%s" % (rt, vname),
                "%s/_Verse/VNI/%s.%s" % (rt, rt.strip("/"), vname),
                "%s/%s.%s_C" % (rt, vname, vname),
                "%s.%s" % (rt, vname),
            ])
        cands.extend([
            "/ElementalSanctum/_Verse.%s" % vname,
            "/_Verse/VNI/ElementalSanctum.%s" % vname,
            "/Game/%s.%s_C" % (vname, vname),
        ])
        for cp in cands:
            try:
                c = unreal.load_class(None, cp)
                if c:
                    verse_classes[vname] = c
                    log("VERSE_CLASS_RESOLVED|%s|%s" % (vname, cp))
                    break
            except Exception:
                pass

    vx_idx = 0
    for name, aliases in VERSE_DEVICES.items():
        a = placer.find_verse_device(aliases, [name] + aliases)
        if a is None and name in verse_classes:
            try:
                loc = unreal.Vector(float(-300 + vx_idx * 120), -300.0, float(placer.base_z if hasattr(placer, "base_z") else 100.0))
                vc = verse_classes[name]
                a = None
                try:
                    a = unreal.EditorLevelLibrary.spawn_actor_from_class(vc, loc, unreal.Rotator(0.0, 0.0, 0.0))
                except Exception as _e1:
                    verse_debug.append("SPAWN_CLS_ERR:%s=%s" % (name, _e1))
                if a is None:
                    try:
                        a = unreal.EditorLevelLibrary.spawn_actor_from_object(vc, loc, unreal.Rotator(0.0, 0.0, 0.0))
                    except Exception as _e2:
                        verse_debug.append("SPAWN_OBJ_ERR:%s=%s" % (name, _e2))
                if a:
                    a.set_actor_label("ES_Verse_" + name)
                    log("VERSE_DEVICE_SPAWNED|%s|%s" % (name, a.get_class().get_path_name()))
                    vx_idx += 1
                else:
                    verse_debug.append("SPAWN_NONE:%s" % name)
            except Exception as _se:
                log("VERSE_DEVICE_SPAWN_ERR|%s|%s" % (name, _se))
        V[name] = a
        if a is None:
            w.missing_devices.append(name)
            log("VERSE_DEVICE_MISSING|%s|place it in the level, then rerun to auto-wire" % name)
        else:
            log("VERSE_DEVICE_FOUND|%s|%s|%s" % (name, describe(a), a.get_class().get_path_name()))

    M = "elemental_roguelike_manager"
    m = V[M]
    for prop in ["WingArenaEntrances", "BossArenaEntrance", "HubTeleporter", "WingSpawners", "BossSpawner",
                 "BossAddSpawners", "DBNODevice", "WipeTrigger", "EscapePortal", "StartRunButton",
                 "EarthPortalButton", "WaterPortalButton", "FirePortalButton", "AirPortalButton",
                 "BuySynergyButton", "BuyHPButton", "BuyDamageButton", "BuySpeedButton", "BuyLuckButton",
                 "BuyShieldButton", "BuyShardMagnetButton", "BuySigilInsightButton", "BuyRevivalButton",
                 "BulkBuyFiveButton", "BulkBuyMaxButton", "BulkBuyFiveButtons", "BulkBuyMaxButtons",
                 "HubTableBillboards", "RoomRewardGranters", "DamageAmplifier", "SpeedModulator",
                 "PurchaseVFX", "PurchaseAudio", "StarterWeaponGranters", "StatusHUD", "MilestoneHUD"]:
        w.wire(m, M, prop, A.get(prop))
    w.wire(m, M, "Shop", V["in_island_shop"])
    w.wire(m, M, "CodeTerminal", V["code_terminal_keypad"])
    w.wire(m, M, "CrystalMiner", V["lobby_crystal_miner"])
    w.wire(m, M, "SynergyController", V["elemental_synergy_controller"])

    K = "code_terminal_keypad"
    for prop in ["TerminalButton", "MilestonePlaques", "SuccessAudio", "SuccessVFX", "LockoutHUD"]:
        w.wire(V[K], K, prop, A.get(prop))
    w.wire(V[K], K, "LoungeCinema", V["hub_lounge_cinema"])

    D = "daily_rewards_device"
    for prop, key in [("ClaimZone", "ClaimZone"), ("RewardVFX", "DailyRewardVFX"), ("RewardAudio", "DailyRewardAudio"),
                      ("StatusBillboard", "DailyStatusBillboard"), ("RewardHUD", "DailyRewardHUD")]:
        w.wire(V[D], D, prop, A.get(key))
    w.wire(V[D], D, "Manager", m)

    C = "hub_lounge_cinema"
    for prop in ["LoungeChairs", "EmotePedestalZone", "EmotePedestalTriggers", "PedestalBillboard", "LoungeAudio",
                 "EmoteBurstVFX", "EmoteChimeAudio", "SeatGlowVFX", "CinemaClips", "BossPreviewsButton",
                 "HighlightsButton", "TipsButton", "NextClipButtons", "PreviousClipButtons",
                 "NowShowingBillboard", "TipBillboards"]:
        w.wire(V[C], C, prop, A.get(prop))

    L = "lobby_crystal_miner"
    for prop in ["CrystalProps", "HitVFX", "ShatterVFX", "HitAudio", "ShatterAudio", "CounterBillboard"]:
        w.wire(V[L], L, prop, A.get(prop))
    w.wire(V[L], L, "Manager", m)

    S = "elemental_synergy_controller"
    for prop in ["SynergyHUD", "SynergyAudio", "SynergyVFX"]:
        w.wire(V[S], S, prop, A.get(prop))

    H = "in_island_shop"
    if V[H] is not None:
        for prop in ["OpenShopButton", "UseReviveButton", "GaleBootsModulator", "ArmoryPassGranter"]:
            w.wire(V[H], H, prop, A.get(prop))
        w.wire(V[H], H, "Manager", m)
    w.verse_debug = verse_debug
    return w, V


SETTINGS_NOTES = [
    "Wing spawners and guard spawners: Enabled at Game Start = Off.",
    "BossSpawner: spawn count 1 (boss rooms clear only when the boss dies).",
    "Teleporters: Teleporter Group = None; Verse calls Teleport directly.",
    "Elimination Manager (ES_WipeTrigger_EliminationManager): Target = Players.",
    "Daily ClaimZone Mutator Zone: cover the treasure room floor so walking in claims.",
    "Cinema clips: 3 Cinematic Sequence devices set to affect Everyone; assign the 3 Level Sequences.",
    "Crystal Prop Manipulator: Can Be Damaged = On.",
    "Shop stays disabled for Release 2 (ShopEnabled = false).",
]


def write_report(placer, w, V, error=None):
    lines = []
    lines.append("ELEMENTAL SANCTUM RELEASE 2 - FULL ISLAND ASSEMBLY REPORT")
    lines.append("Catalog: %s (%d entries)" % (placer.cat.source, len(placer.cat.paths)))
    lines.append("")
    lines.append("== Device class resolution ==")
    for k, r in sorted(placer.cat.resolved.items()):
        lines.append("%s -> %s" % (k, (r["path"] + ("" if r["matched_kind"] == k else " (fallback %s)" % r["matched_kind"])) if r else "NOT FOUND"))
    lines.append("")
    lines.append("== Placed this run (%d) ==" % len(placer.placed))
    for lab, kind, loc in placer.placed:
        lines.append("PLACED %s [%s] (%.0f, %.0f, %.0f)" % (lab, kind, loc[0], loc[1], loc[2]))
    lines.append("")
    lines.append("== Already present, reused (%d) ==" % len(placer.reused))
    for lab, matched, kind in placer.reused:
        lines.append("REUSED %s (matched '%s') [%s]" % (lab, matched, kind))
    lines.append("")
    lines.append("== Failed to place (%d) ==" % len(placer.failed))
    for lab, kind, why in placer.failed:
        lines.append("FAILED %s [%s] %s" % (lab, kind, why))
    lines.append("")
    lines.append("== Verse devices ==")
    for name in VERSE_DEVICES:
        lines.append("%s: %s" % (name, ("found as '%s'" % describe(V.get(name))) if V.get(name) is not None else "NOT PLACED"))
    lines.append("")
    lines.append("== Auto-wired @editable properties (%d) ==" % len(w.wired))
    for vn, prop, note in w.wired:
        lines.append("WIRED %s.%s %s" % (vn, prop, note))
    lines.append("")
    lines.append("== Already wired, left unchanged (%d) ==" % len(w.kept))
    for vn, prop, note in w.kept:
        lines.append("KEPT %s.%s %s" % (vn, prop, note))
    lines.append("")
    lines.append("== Remaining manual wires (%d) ==" % len(w.manual))
    for vn, prop, why in w.manual:
        lines.append("MANUAL %s.%s - %s" % (vn, prop, why))
    lines.append("")
    lines.append("== Device settings to confirm in the Details panel ==")
    for s in SETTINGS_NOTES:
        lines.append("- " + s)
    lines.append("")
    lines.append("== Notes ==")
    lines.extend([o for o in OUT if o.startswith("NOTE|") or o.startswith("FLOOR_Z") or o.startswith("HUB_CENTER")])
    if error:
        lines.append("")
        lines.append("EXCEPTION:")
        lines.append(error)
    lines.append("")
    lines.append("TOTAL_LEVEL_ACTORS|%d" % len(placer.sub.get_all_level_actors()))
    with open(REPORT_PATH, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print("REPORT_WRITTEN|" + REPORT_PATH)


def main():
    placer = None
    w = Wirer.__new__(Wirer)
    w.wired, w.kept, w.manual, w.missing_devices = [], [], [], []
    V = {}
    err = None
    try:
        cat = Catalog(unreal)
        placer = Placer(unreal, cat, PREFIX)
        log("INITIAL_ACTORS|%d" % len(placer.actors))
        with unreal.ScopedEditorTransaction("Assemble Elemental Sanctum Release 2"):
            A = build(placer)
            w, V = wire_all(placer, A)
            # Deduplicate IslandSettings actors so UEFN validation has exactly 1 IslandSettings
            is_info = "unknown"
            try:
                is_actors = []
                for a in unreal.EditorLevelLibrary.get_all_level_actors():
                    cn = a.get_class().get_name().lower()
                    lb = a.get_actor_label().lower()
                    if (
                        "islandsettings" in cn
                        or "island_settings" in cn
                        or "minigamesettings" in cn
                        or "island settings" in lb
                        or "islandsettings" in lb
                    ):
                        is_actors.append(a)
                is_info = "found=%d(%s)" % (len(is_actors), ",".join("%s[%s]" % (x.get_actor_label(), x.get_class().get_name()) for x in is_actors[:5]))
                if len(is_actors) > 1:
                    for dup in is_actors[1:]:
                        unreal.EditorLevelLibrary.destroy_actor(dup)
                    is_info += "|removed=%d" % (len(is_actors) - 1)
                    log("ISLAND_SETTINGS_DEDUPED|%s" % is_info)
                else:
                    log("ISLAND_SETTINGS_OK|%s" % is_info)
            except Exception as _ise:
                is_info = "err=%s" % _ise
                log("ISLAND_SETTINGS_WARN|%s" % _ise)
        try:
            unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level()
            log("LEVEL_SAVED")
        except Exception as e:
            log("LEVEL_SAVE_SKIPPED|%s" % e)
        try:
            all_a = unreal.EditorLevelLibrary.get_all_level_actors()
            summary = [
                "ES_R2_STATUS_SUMMARY",
                "TOTAL_ACTORS=%d" % len(all_a),
                "PLACED=%d FAILED=%d" % (len(placer.placed), len(placer.failed)),
                "WIRED=%d MANUAL=%d" % (len(w.wired), len(w.manual)),
                "VERSE_FOUND=%d/%d" % (sum(1 for v in V.values() if v is not None), len(VERSE_DEVICES)),
                "VERSE_KEYS=" + ",".join("%s:%s" % (k, "OK" if V.get(k) else "MISSING") for k in VERSE_DEVICES),
                "FAILED_SAMPLE=" + ",".join(str(x[0]) for x in placer.failed[:10]),
                "ISLAND_SETTINGS=" + is_info,
                "VERSE_DEBUG=" + " | ".join(getattr(w, "verse_debug", [])[:10]),
            ]
            with open(r"C:\Users\user\es_r2_status.txt", "w", encoding="utf-8") as sf:
                sf.write("\n".join(summary) + "\n")
        except Exception as _se:
            log("SUMMARY_WARN|%s" % _se)
    except Exception:
        err = traceback.format_exc()
        log(err)
    if placer is None:
        with open(REPORT_PATH, "w", encoding="utf-8") as f:
            f.write("ASSEMBLY FAILED BEFORE START\n" + (err or "") + "\n" + "\n".join(OUT))
    else:
        write_report(placer, w, V, err)
    print("ES_FULL_ASSEMBLY_DONE")


main()
