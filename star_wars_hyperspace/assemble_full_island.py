r"""
Star Wars Hyperspace - full island assembly for the UEFN editor (Python).

Run inside UEFN: Tools > Execute Python Script, or from the Python console:
    exec(open(r"C:\Users\user\sw_assemble_full_island.py").read())

Reads C:\Users\user\uefn_crd_catalog.txt and resolves Creative device classes
dynamically from the /CRD_* plugin paths. Existing actors with the same label
are reused, never duplicated, so a second run places nothing new.

Places the Rebel/Hyperspace freighter hub, 4 player spawn pads, character and
ship bulk-buy upgrade booths, the walk-in Daily Rewards Treasure Alcove, the
Space Gunnery / Ship Hull battle deck, the 5 planet Sector Arenas (3 stages
each) and each planet's Boss Arena, then places missing compiled Verse devices
and fills empty @editable properties that UEFN exposes to Python.
Writes C:\Users\user\sw_full_assembly_report.txt.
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
            # Catalog file missing: scan the asset registry directly (UEFN 6.0 multi-class scan).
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
        # Skip non-Actor assets and disallowed internal Creative meshes/materials (UEFN 6.0 validation).
        low = base.lower()
        bname = low.split(".")[-1].split("/")[-1]
        for bad_dir in (
            "/materials/", "/textures/", "/ui/", "/icons/", "/meshes/", "/fx/",
            "niagara", "cp_devicezone_holobase", "/devicezone_base/meshes/",
            "simulationentity", "chaosdebugdraw",
        ):
            if bad_dir in low:
                return None
        for bad_pfx in ("mi_", "m_", "t_", "s_", "wbp_", "ns_", "sm_"):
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
            for p in self.candidates(k)[:12]:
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


# ===========================================================================
# STAR WARS HYPERSPACE - island layout and wiring
# ===========================================================================
REPORT_PATH = r"C:\Users\user\sw_full_assembly_report.txt"
PREFIX = "StarWarsHyperspace"

DEVICE_KINDS.update({
    "lock": dict(plugin=["lock"], include=["lock"], exclude=["locker", "block"]),
    "damage_volume": dict(plugin=["damagevolume"], include=["damage", "volume"], exclude=[]),
    "vehicle_spawner": dict(plugin=["vehiclespawner"], include=["vehicle", "spawner"], exclude=[]),
    "item_remover": dict(plugin=["itemremover"], include=["remover"], exclude=[]),
    "input_trigger": dict(plugin=["inputtrigger"], include=["input", "trigger"], exclude=[]),
    "movement_modulator": dict(plugin=["movementmodulator"], include=["modulator"], exclude=[]),
    "down_but_not_out": dict(plugin=["downbutnotout", "dbno"], include=[], any_of=["downbutnotout", "dbno"], exclude=[]),
})

# Planet origins from legacy_v1/world_production/architectural_blueprints (world cm).
# Planet order follows UEFN_WIRING_GUIDE_V2: Tatooine, Hoth, Endor, Bespin, Death Star.
PLANETS = [
    # planet index (1-based), key, origin (x, y), stage centres local (x, y, z), boss local (x, y, z)
    (1, "Tatooine", (100000.0, 0.0), [(3000.0, 0.0, 0.0), (9600.0, 0.0, 0.0), (16800.0, 0.0, 0.0)], (16800.0, 0.0, 0.0)),
    (2, "Hoth", (100000.0, 200000.0), [(3200.0, 0.0, 0.0), (9400.0, 0.0, 0.0), (18000.0, 0.0, -300.0)], (18000.0, 0.0, -300.0)),
    (3, "Endor", (100000.0, 300000.0), [(12200.0, 0.0, 0.0), (15100.0, 0.0, 0.0), (16600.0, 0.0, 0.0)], (16600.0, 0.0, 0.0)),
    (4, "Bespin", (100000.0, 100000.0), [(0.0, 0.0, 0.0), (6600.0, 0.0, 0.0), (15200.0, 0.0, -400.0)], (15200.0, 0.0, -400.0)),
    (5, "DeathStar", (100000.0, 400000.0), [(4000.0, 0.0, 0.0), (11800.0, 0.0, 0.0), (25200.0, 0.0, 600.0)], (25200.0, 0.0, 600.0)),
]
# Space Gunnery / Ship Hull battle deck, south of the freighter hub.
SPACE_DECK = (0.0, -60000.0)
NAV_DESTINATIONS = ["Tatooine", "Hoth", "Endor", "Bespin", "DeathStar", "EndlessOuterRim"]
PATHS = ["JediSentinel", "SithMarauder", "MandalorianBountyHunter", "RebelTech"]
INPUTS = ["AbilityInput", "ReloadInput", "DashInput", "FireInput", "CycleTargetInput", "RepairInput", "ShieldInput", "MenuInput"]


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

    # ---- Rebel / Hyperspace freighter hub: 4 player spawn pads --------------
    pads = []
    existing_pads = sorted(placer.existing_of_kind("player_spawner"), key=describe)
    slots = [(-750.0, 1200.0), (-250.0, 1200.0), (250.0, 1200.0), (750.0, 1200.0)]
    for i in range(4):
        label = "SW_PlayerSpawn_%d" % (i + 1)
        aliases = ["Player %d Spawn Pad" % (i + 1), "Player Spawn Pad %d" % (i + 1)]
        found, _ = placer.find_existing([label] + aliases)
        if found is None and i < len(existing_pads) and existing_pads[i] not in pads:
            cand = existing_pads[i]
            pads.append(cand)
            placer.reused.append((label, describe(cand), "player_spawner"))
            log("EXISTS|%s|matched existing pad '%s'" % (label, describe(cand)))
            continue
        pads.append(placer.place("player_spawner", label, P(*slots[i]), yaw=-90.0, aliases=aliases))
    A["PlayerSpawners"] = pads

    # Nav-computer: six destination buttons (cockpit side of the hub).
    nav = []
    for i, dest in enumerate(NAV_DESTINATIONS):
        nav.append(placer.place("button", "SW_NavComputer_%d_%s" % (i, dest), P(2200.0 + i * 250.0, 1300.0), yaw=180.0))
    A["NavComputerButtons"] = nav
    A["HubReturnPad"] = placer.place("teleporter", "SW_HubReturnPad", P(0.0, 0.0))
    A["SmugglingStashZone"] = placer.place("mutator_zone", "SW_SmugglingStashZone", P(2550.0, 0.0))
    placer.place("billboard", "SW_Hub_TitleBillboard", P(0.0, 600.0, 350.0), yaw=-90.0)

    # Path weapon granters (4) + starter supplies + inventory remover + DBNO.
    A["PathWeaponGranters"] = [placer.place("item_granter", "SW_PathWeaponGranter_%d_%s" % (i, p), P(-2600.0 + i * 300.0, 300.0)) for i, p in enumerate(PATHS)]
    A["StarterSupplyGranter"] = placer.place("item_granter", "SW_StarterSupplyGranter", P(-1400.0, 300.0))
    A["InventoryRemover"] = placer.place("item_remover", "SW_InventoryRemover", P(-1100.0, 300.0))
    A["DownButNotOut"] = placer.place("down_but_not_out", "SW_DownButNotOut", P(-800.0, 300.0))

    # ---- Bulk-buy upgrade booths (Upgrade Bay): character + ship ------------
    A["CharBoothZone"] = placer.place("mutator_zone", "SW_CharacterUpgradeBooth_BulkBuyZone", P(-1350.0, -1650.0))
    A["CharPurchaseAudio"] = placer.place("audio_player", "SW_CharacterUpgradeBooth_Audio", P(-1350.0, -1900.0, 200.0))
    placer.place("billboard", "SW_CharacterUpgradeBooth_Billboard", P(-1350.0, -2100.0, 300.0))
    A["ShipBoothZone"] = placer.place("mutator_zone", "SW_ShipUpgradeBooth_BulkBuyZone", P(-450.0, -1650.0))
    A["ShipPurchaseAudio"] = placer.place("audio_player", "SW_ShipUpgradeBooth_Audio", P(-450.0, -1900.0, 200.0))
    placer.place("billboard", "SW_ShipUpgradeBooth_Billboard", P(-450.0, -2100.0, 300.0))
    # Supply shop (earned Beskar / Holocrons, disabled by default).
    A["ShopZone"] = placer.place("mutator_zone", "SW_SupplyShopZone", P(1500.0, 0.0))

    # ---- Walk-in Daily Rewards Treasure Alcove (galley) ---------------------
    A["ClaimZone"] = placer.place("mutator_zone", "SW_DailyRewards_ClaimZone", P(900.0, -2800.0))
    A["DailyRewardVFX"] = placer.place("vfx_spawner", "SW_DailyRewards_VFX", P(900.0, -2800.0, 100.0))
    A["DailyRewardAudio"] = placer.place("audio_player", "SW_DailyRewards_Audio", P(1200.0, -2800.0, 200.0))
    A["DailyStatusBillboard"] = placer.place("billboard", "SW_DailyRewards_Billboard", P(900.0, -3100.0, 300.0))
    A["TreasureDrop"] = placer.place("item_spawner", "SW_DailyRewards_TreasureDrop", P(900.0, -2650.0, 50.0))

    # ---- Combat engine support devices --------------------------------------
    A["PlayerSpeedModulator"] = placer.place("movement_modulator", "SW_PlayerSpeedModulator", P(-2400.0, -1200.0))
    A["EnemySpeedModulator"] = placer.place("movement_modulator", "SW_EnemySpeedModulator", P(-2400.0, -900.0))
    A["StatusHUD"] = placer.place("hud_message", "SW_StatusHUD", P(-2400.0, -600.0))
    A["AmmoGranter"] = placer.place("item_granter", "SW_AmmoGranter", P(-2400.0, -300.0))
    A["EliminationWeaponDrops"] = [placer.place("item_spawner", "SW_EliminationWeaponDrop_%d" % (i + 1), P(-2900.0, -1500.0 + i * 300.0)) for i in range(2)]
    A["EliminationSupplyDrops"] = [placer.place("item_spawner", "SW_EliminationSupplyDrop_%d" % (i + 1), P(-2900.0, -900.0 + i * 300.0)) for i in range(2)]
    A["RoomClearWeaponDrops"] = [placer.place("item_spawner", "SW_RoomClearWeaponDrop_%d" % (i + 1), P(-2900.0, -300.0 + i * 300.0)) for i in range(2)]
    A["BossWeaponDrops"] = [placer.place("item_spawner", "SW_BossWeaponDrop_%d" % (i + 1), P(-2900.0, 300.0 + i * 300.0)) for i in range(2)]
    A["ForceVFX"] = placer.place("vfx_spawner", "SW_ForceVFX", P(-2100.0, -1200.0, 150.0))
    A["ForceAudio"] = placer.place("audio_player", "SW_ForceAudio", P(-2100.0, -900.0, 150.0))
    for i, name in enumerate(INPUTS):
        A[name] = placer.place("input_trigger", "SW_" + name, P(-3300.0, -1500.0 + i * 250.0))
    A["HyperspaceVFX"] = placer.place("vfx_spawner", "SW_HyperspaceVFX", P(0.0, -600.0, 300.0))
    A["HyperspaceAudio"] = placer.place("audio_player", "SW_HyperspaceAudio", P(300.0, -600.0, 300.0))
    A["ClearAudio"] = placer.place("audio_player", "SW_ClearAudio", P(-300.0, -600.0, 300.0))

    # ---- Space Gunnery / Ship Hull battle deck ------------------------------
    sx, sy = SPACE_DECK
    A["SpaceArrivalPads"] = [placer.place("teleporter", "SW_Space_ArrivalPad_%d" % (i + 1), P(sx - 750.0 + i * 500.0, sy - 3000.0)) for i in range(4)]
    A["TIESpawners"] = [placer.place("guard_spawner", "SW_Space_TIESpawner_%d" % (i + 1), P(sx - 3000.0 + i * 2000.0, sy + 2500.0, 800.0)) for i in range(4)]
    A["CruiserTurretSpawners"] = [placer.place("guard_spawner", "SW_Space_CruiserTurretSpawner_%d" % (i + 1), P(sx - 1500.0 + i * 3000.0, sy + 4500.0, 400.0)) for i in range(2)]
    A["TrenchTurretSpawners"] = [placer.place("guard_spawner", "SW_Space_TrenchTurretSpawner_%d" % (i + 1), P(sx - 1000.0 + i * 2000.0, sy + 6000.0)) for i in range(2)]
    A["ExhaustPortSpawner"] = placer.place("guard_spawner", "SW_Space_ExhaustPortSpawner", P(sx, sy + 7500.0))
    A["StarfighterSpawners"] = [placer.place("vehicle_spawner", "SW_Space_StarfighterSpawner_%d" % (i + 1), P(sx - 2000.0 + i * 4000.0, sy - 1000.0)) for i in range(2)]
    placer.place("billboard", "SW_Space_GunneryBillboard", P(sx, sy - 3400.0, 400.0), yaw=90.0)
    placer.place("billboard", "SW_Space_HullStatusBillboard", P(sx + 1200.0, sy - 3400.0, 400.0), yaw=90.0)
    placer.place("vfx_spawner", "SW_Space_HullVFX", P(sx, sy - 2000.0, 200.0))

    # ---- Sector arenas (5 planets x 3 stages) and boss arenas ----------------
    landing, troops, bosses = [], [], []
    for pidx, key, (ox, oy), stages, boss in PLANETS:
        for s, (lx, ly, lz) in enumerate(stages):
            idx = (pidx - 1) * 3 + s
            landing.append(placer.place("teleporter", "SW_%s_Stage%d_LandingPad" % (key, s + 1), P(ox + lx, oy + ly - 1200.0, lz)))
            if s < 2:
                troops.append(placer.place("guard_spawner", "SW_%s_Stage%d_TroopSpawner" % (key, s + 1), P(ox + lx, oy + ly + 1200.0, lz)))
            else:
                # Stage 3 of each planet is its boss arena; troop slot kept for array alignment.
                troops.append(placer.place("guard_spawner", "SW_%s_Stage3_BossArena_TroopSpawner" % key, P(ox + lx - 1500.0, oy + ly + 1200.0, lz)))
                bosses.append(placer.place("guard_spawner", "SW_%s_BossArena_BossSpawner" % key, P(ox + boss[0], oy + boss[1] + 1800.0, boss[2])))
                placer.place("billboard", "SW_%s_BossArena_Billboard" % key, P(ox + boss[0], oy + boss[1] + 2600.0, boss[2] + 400.0), yaw=-90.0)
            placer.place("item_spawner", "SW_%s_Stage%d_LootDrop" % (key, s + 1), P(ox + lx + 800.0, oy + ly, lz + 50.0))
    A["PlanetLandingPads"] = landing
    A["PlanetTroopSpawners"] = troops
    A["PlanetBossSpawners"] = bosses
    # Death Star trench: dedicated finale markers.
    placer.place("teleporter", "SW_DeathStar_BossArena_ReturnToHub", P(100000.0 + 2000.0, 400000.0 + 22000.0, 6000.0))
    return A


VERSE_DEVICES = {
    "sw_combat_engine": ["sw_combat_engine"],
    "sw_character_upgrade_booth": ["sw_character_upgrade_booth"],
    "sw_ship_upgrade_booth": ["sw_ship_upgrade_booth"],
    "sw_supply_shop": ["sw_supply_shop"],
    "daily_rewards_device": ["daily_rewards_device"],
    "sw_hyperspace_director": ["sw_hyperspace_director"],
}
VERSE_SPOTS = {
    "sw_combat_engine": (-2000.0, 0.0),
    "sw_character_upgrade_booth": (-1350.0, -1400.0),
    "sw_ship_upgrade_booth": (-450.0, -1400.0),
    "sw_supply_shop": (1500.0, 300.0),
    "daily_rewards_device": (600.0, -2800.0),
    "sw_hyperspace_director": (0.0, 300.0),
}



def discover_verse_classes(device_names, project_hints=()):
    """Dynamic UEFN 6.0 multi-root VerseClass & GUID mount discovery (no hardcoded GUIDs)."""
    verse_classes = {}
    verse_debug = []
    guid_re = re.compile(r"^/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")
    try:
        ar = unreal.AssetRegistryHelpers.get_asset_registry()
        for ad in ar.get_all_assets():
            an = str(ad.asset_name)
            pn = str(ad.package_name)
            cls_n = str(ad.asset_class_path.asset_name) if hasattr(ad, "asset_class_path") else ""
            if cls_n != "VerseClass" and "Blueprint" not in cls_n:
                continue
            an_n = norm(an)
            for vname in device_names:
                if vname in verse_classes:
                    continue
                if norm(vname) == an_n or an_n == "bp" + norm(vname):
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

    # Dynamically discover project mount roots (including ANY project GUID mount /<guid>/_Verse.<name>)
    roots = ["/_Verse"]
    try:
        ar2 = unreal.AssetRegistryHelpers.get_asset_registry()
        for r in ar2.get_sub_paths("/", False):
            rs = str(r).rstrip("/")
            if not rs or rs in roots:
                continue
            low_r = rs.lower()
            if (
                guid_re.match(rs)
                or any(h.lower() in low_r for h in project_hints)
                or "verse" in low_r
            ):
                roots.append(rs)
    except Exception:
        pass
    log("VERSE_SCAN_ROOTS|%s" % ",".join(roots))

    for vname in device_names:
        if vname in verse_classes:
            continue
        cands = []
        for rt in roots:
            rt_clean = rt.strip("/")
            cands.extend([
                "%s/_Verse.%s" % (rt, vname),
                "%s/_Verse/VNI/%s.%s" % (rt, rt_clean, vname),
                "%s/%s.%s_C" % (rt, vname, vname),
                "%s.%s" % (rt, vname),
            ])
        for h in project_hints:
            cands.extend([
                "/%s/_Verse.%s" % (h, vname),
                "/_Verse/VNI/%s.%s" % (h, vname),
            ])
        cands.append("/Game/%s.%s_C" % (vname, vname))
        for cp in cands:
            try:
                c = unreal.load_class(None, cp) or unreal.load_object(None, cp)
                if c:
                    verse_classes[vname] = c
                    verse_debug.append("ROOT_OK:%s=%s" % (vname, cp))
                    break
            except Exception:
                pass
    return verse_classes, verse_debug


def deduplicate_island_settings():
    """Ensure strictly ONE IslandSettings / FortMinigameSettingsBuilding actor exists in the level."""
    try:
        is_actors = []
        for a in unreal.EditorLevelLibrary.get_all_level_actors():
            cn = a.get_class().get_name().lower()
            cp = a.get_class().get_path_name().lower()
            lb = a.get_actor_label().lower()
            if (
                "islandsettings" in cn
                or "island_settings" in cn
                or "minigamesettings" in cn
                or "experiencesettings" in cn
                or "fortminigamesettingsbuilding" in cn
                or "device_experiencesettings" in cp
                or "island settings" in lb
                or "islandsettings" in lb
            ):
                is_actors.append(a)
        info = "found=%d(%s)" % (
            len(is_actors),
            ",".join("%s[%s]" % (x.get_actor_label(), x.get_class().get_name()) for x in is_actors[:5]),
        )
        if len(is_actors) > 1:
            for dup in is_actors[1:]:
                unreal.EditorLevelLibrary.destroy_actor(dup)
            info += "|removed=%d" % (len(is_actors) - 1)
            log("ISLAND_SETTINGS_DEDUPED|%s" % info)
        else:
            log("ISLAND_SETTINGS_OK|%s" % info)
        return info
    except Exception as e:
        log("ISLAND_SETTINGS_WARN|%s" % e)
        return "err=%s" % e


def cleanup_disallowed_actors():
    """Pre-save UEFN 6.0 publishing validation guard: destroy stray SimulationEntity,
    ChaosDebugDrawComponent actors, and StaticMeshActors referencing internal /Game/Creative/Devices/ meshes."""
    cleaned = []
    try:
        actors = list(unreal.EditorLevelLibrary.get_all_level_actors())
        for a in actors:
            reason = None
            try:
                cls = a.get_class()
                cn = cls.get_name()
                cp = cls.get_path_name()
                cn_l = cn.lower()
                cp_l = cp.lower()
                lb = a.get_actor_label()
                # 1. Disallowed SceneGraph / Entity experimental actors
                if "simulationentity" in cn_l or "/script/entity." in cp_l:
                    reason = "SimulationEntity"
                # 2. Disallowed ChaosDebugDraw actors or components
                elif "chaosdebugdraw" in cn_l or "chaosdebugdraw" in cp_l:
                    reason = "ChaosDebugDrawActor"
                else:
                    try:
                        comps = a.get_components_by_class(unreal.ActorComponent)
                    except Exception:
                        comps = []
                    for comp in comps:
                        ccn = comp.get_class().get_name().lower()
                        ccp = comp.get_class().get_path_name().lower()
                        if "chaosdebugdrawcomponent" in ccn or "chaosdebugdrawcomponent" in ccp:
                            reason = "ChaosDebugDrawComponent"
                            break
                        if "simulationentity" in ccn or "/script/entity." in ccp:
                            reason = "SimulationEntityComponent"
                            break
                # 3. StaticMeshActor referencing illegal internal /Game/Creative/Devices/ mesh/material
                if reason is None and cn_l == "staticmeshactor":
                    try:
                        smcs = a.get_components_by_class(unreal.StaticMeshComponent)
                    except Exception:
                        smcs = []
                    for smc in smcs:
                        try:
                            sm = smc.get_editor_property("static_mesh")
                            if sm:
                                smp = sm.get_path_name().lower()
                                if "/game/creative/devices/" in smp or "cp_devicezone_holobase" in smp:
                                    reason = "IllegalCreativeDeviceMesh:%s" % sm.get_name()
                                    break
                        except Exception:
                            pass
                        try:
                            for mi in range(smc.get_num_materials()):
                                mat = smc.get_material(mi)
                                if mat and "/game/creative/devices/" in mat.get_path_name().lower():
                                    reason = "IllegalCreativeDeviceMaterial:%s" % mat.get_name()
                                    break
                        except Exception:
                            pass
                        if reason:
                            break
                if reason is not None:
                    unreal.EditorLevelLibrary.destroy_actor(a)
                    cleaned.append((lb, cn, reason))
                    log("CLEANED_DISALLOWED|%s|%s|%s" % (lb, cn, reason))
            except Exception as _ae:
                log("CLEANUP_ACTOR_WARN|%s" % _ae)
    except Exception as e:
        log("CLEANUP_DISALLOWED_WARN|%s" % e)
    log("CLEANUP_DISALLOWED_TOTAL|%d" % len(cleaned))
    return cleaned


def save_all_packages():
    """Save current level and all dirty packages cleanly for UEFN Upload to Private Version."""
    saved_dirty = False
    try:
        saved_dirty = bool(unreal.EditorLoadingAndSavingUtils.save_dirty_packages(True, True))
        log("DIRTY_PACKAGES_SAVED|%s" % saved_dirty)
    except Exception as e:
        log("DIRTY_PACKAGES_SAVE_WARN|%s" % e)
    try:
        unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level()
        log("LEVEL_SAVED")
    except Exception as e:
        log("LEVEL_SAVE_SKIPPED|%s" % e)
    return saved_dirty


_SW_VERSE_CACHE = {}


def ensure_verse_device(placer, name, hx, hy, z):
    a = placer.find_verse_device(VERSE_DEVICES[name], [name, "SW_Verse_" + name])
    if a is not None:
        log("VERSE_DEVICE_FOUND|%s|%s" % (name, describe(a)))
        return a
    if not _SW_VERSE_CACHE:
        cls_map, dbg = discover_verse_classes(list(VERSE_DEVICES.keys()), ("StarWars", "Hyperspace", "StarWarsHyperspace"))
        _SW_VERSE_CACHE["classes"] = cls_map
        _SW_VERSE_CACHE["debug"] = dbg
    cls = _SW_VERSE_CACHE.get("classes", {}).get(name)
    dx, dy = VERSE_SPOTS[name]
    loc = unreal.Vector(hx + dx, hy + dy, z)
    if cls is not None:
        try:
            actor = placer.sub.spawn_actor_from_class(cls, loc)
            if actor:
                label = "SW_Verse_" + name
                actor.set_actor_label(label)
                try:
                    actor.set_folder_path(PREFIX + "/Verse")
                except Exception:
                    pass
                placer.by_label[label] = actor
                placer.actors.append(actor)
                placer.placed.append((label, "verse:" + name, (loc.x, loc.y, loc.z)))
                log("VERSE_PLACED|%s|%s" % (name, cls.get_path_name() if hasattr(cls, "get_path_name") else str(cls)))
                return actor
        except Exception as e:
            log("VERSE_SPAWN_ERROR|%s|%s" % (name, e))
    log("VERSE_DEVICE_MISSING|%s|not in level and no compiled VerseClass found; compile Verse, then rerun to auto-spawn and wire" % name)
    return None

def wire_all(placer, A, hx, hy, z):
    w = Wirer(placer)
    V = {}
    for name in VERSE_DEVICES:
        V[name] = ensure_verse_device(placer, name, hx, hy, z)
        if V[name] is None:
            w.missing_devices.append(name)

    C = "sw_combat_engine"
    for prop in ["PlayerSpeedModulator", "EnemySpeedModulator", "StatusHUD", "AmmoGranter", "EliminationWeaponDrops",
                 "EliminationSupplyDrops", "RoomClearWeaponDrops", "BossWeaponDrops", "ForceVFX", "ForceAudio"]:
        w.wire(V[C], C, prop, A.get(prop))

    B = "sw_character_upgrade_booth"
    w.wire(V[B], B, "Combat", V[C])
    w.wire(V[B], B, "BoothZone", A.get("CharBoothZone"))
    w.wire(V[B], B, "PurchaseAudio", A.get("CharPurchaseAudio"))

    S = "sw_ship_upgrade_booth"
    w.wire(V[S], S, "Combat", V[C])
    w.wire(V[S], S, "BoothZone", A.get("ShipBoothZone"))
    w.wire(V[S], S, "PurchaseAudio", A.get("ShipPurchaseAudio"))

    H = "sw_supply_shop"
    w.wire(V[H], H, "Combat", V[C])
    w.wire(V[H], H, "ShopZone", A.get("ShopZone"))

    D = "daily_rewards_device"
    w.wire(V[D], D, "Combat", V[C])
    for prop, key in [("ClaimZone", "ClaimZone"), ("RewardVFX", "DailyRewardVFX"), ("RewardAudio", "DailyRewardAudio"),
                      ("StatusBillboard", "DailyStatusBillboard"), ("TreasureDrop", "TreasureDrop")]:
        w.wire(V[D], D, prop, A.get(key))

    M = "sw_hyperspace_director"
    m = V[M]
    w.wire(m, M, "Combat", V[C])
    w.wire(m, M, "CharacterUpgrades", V[B])
    w.wire(m, M, "ShipUpgrades", V[S])
    w.wire(m, M, "SupplyShop", V[H])
    for prop in ["NavComputerButtons", "HubReturnPad", "SmugglingStashZone", "PathWeaponGranters", "StarterSupplyGranter",
                 "InventoryRemover", "DownButNotOut", "SpaceArrivalPads", "TIESpawners", "CruiserTurretSpawners",
                 "TrenchTurretSpawners", "ExhaustPortSpawner", "StarfighterSpawners", "PlanetLandingPads",
                 "PlanetTroopSpawners", "PlanetBossSpawners"] + INPUTS + ["HyperspaceVFX", "HyperspaceAudio", "ClearAudio"]:
        w.wire(m, M, prop, A.get(prop))
    return w, V


SETTINGS_NOTES = [
    "Guard Spawners (troops, bosses, TIE, turrets, exhaust port): Enabled at Game Start = Off; Despawn Guards When Disabled = Off.",
    "Boss spawners SW_<Planet>_BossArena_BossSpawner must spawn only boss characters.",
    "Item Spawners: spawn on game start Off, automatic respawn Off.",
    "Item Granters: grant only when triggered by Verse.",
    "Input Triggers: assign distinct controls (ability, reload, dash, fire, cycle target, repair, shield, menu).",
    "Mutator Zones (booth zones, ClaimZone, stash): Affects = Players. ClaimZone must cover the Daily Rewards alcove floor.",
    "Teleporters: Verse teleports players directly; leave target groups unlinked unless desired.",
    "Island: co-op up to 4 players, respawning + Down But Not Out on, friendly fire off, persistence on.",
    "StarfighterSpawners are optional; delete them for an on-foot space sector and clear the array.",
    "Paid V-Bucks shop is not part of V2; sw_supply_shop stays disabled (ShopEnabled = false).",
]


def write_report(placer, w, V, planned, error=None):
    lines = ["STAR WARS HYPERSPACE - FULL ISLAND ASSEMBLY REPORT", ""]
    lines.append("Catalog: %s (%d entries)" % (placer.cat.source, len(placer.cat.paths)))
    lines.append("PLANNED_ASSEMBLY_ACTORS|%d" % planned)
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
    try:
        lines.append("")
        lines.append("TOTAL_LEVEL_ACTORS|%d" % len(placer.sub.get_all_level_actors()))
    except Exception:
        pass
    with open(REPORT_PATH, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print("REPORT_WRITTEN|" + REPORT_PATH)


def main():
    placer = None
    w = Wirer.__new__(Wirer)
    w.wired, w.kept, w.manual, w.missing_devices = [], [], [], []
    V = {}
    planned = 0
    err = None
    try:
        cat = Catalog(unreal)
        placer = Placer(unreal, cat, PREFIX)
        log("INITIAL_ACTORS|%d" % len(placer.actors))
        is_info = "unknown"
        cleaned = []
        with unreal.ScopedEditorTransaction("Assemble Star Wars Hyperspace"):
            A = build(placer)
            z = placer.floor_z
            hx, hy = hub_center(placer)
            w, V = wire_all(placer, A, hx, hy, z)
            is_info = deduplicate_island_settings()
            cleaned = cleanup_disallowed_actors()
        planned = len(placer.placed) + len(placer.reused)
        save_all_packages()
        try:
            all_a = unreal.EditorLevelLibrary.get_all_level_actors()
            summary = [
                "SW_V2_STATUS_SUMMARY",
                "TOTAL_ACTORS=%d" % len(all_a),
                "PLACED=%d REUSED=%d FAILED=%d" % (len(placer.placed), len(placer.reused), len(placer.failed)),
                "WIRED=%d MANUAL=%d" % (len(w.wired), len(w.manual)),
                "VERSE_FOUND=%d/%d" % (sum(1 for v in V.values() if v is not None), len(VERSE_DEVICES)),
                "VERSE_KEYS=" + ",".join("%s:%s" % (k, "OK" if V.get(k) else "MISSING") for k in VERSE_DEVICES),
                "ISLAND_SETTINGS=" + is_info,
                "CLEANED_DISALLOWED=%d" % len(cleaned),
                "VERSE_DEBUG=" + " | ".join(_SW_VERSE_CACHE.get("debug", [])[:10]),
            ]
            for line in summary:
                log(line)
            with open(r"C:\Users\user\sw_v2_status.txt", "w", encoding="utf-8") as sf:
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
        write_report(placer, w, V, planned, err)
    print("SW_FULL_ASSEMBLY_DONE")


main()
