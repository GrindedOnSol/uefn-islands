r"""
Wizarding Academy - full island assembly for the UEFN editor (Python).

Run inside UEFN: Tools > Execute Python Script, or from the Python console:
    exec(open(r"C:\Users\user\wa_assemble_full_island.py").read())

Reads C:\Users\user\uefn_crd_catalog.txt and resolves Creative device classes
dynamically from the /CRD_* plugin paths. Existing actors with the same label
are reused, never duplicated, so a second run places nothing new.

Places the Great Hall / Academy Hub, the 4 Houses on the Sorting Dais, 4 player
spawn pads, the 8 bulk-buy upgrade lecterns (+1 / +5 / Max), the walk-in Daily
Rewards Treasure Alcove, the Portrait Gallery lounge, the Rune Terminal, the
cauldron nook, the 25 Spell Trial Arenas and the 5 Boss Arenas, then places
missing compiled Verse devices and fills empty @editable properties that UEFN
exposes to Python. Writes C:\Users\user\wa_full_assembly_report.txt.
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
# WIZARDING ACADEMY - island layout and wiring
# ===========================================================================
REPORT_PATH = r"C:\Users\user\wa_full_assembly_report.txt"
PREFIX = "WizardingAcademy"

DEVICE_KINDS.update({
    "lock": dict(plugin=["lock"], include=["lock"], exclude=["locker", "block"]),
    "damage_volume": dict(plugin=["damagevolume"], include=["damage", "volume"], exclude=[]),
    "item_remover": dict(plugin=["itemremover"], include=["remover"], exclude=[]),
    "input_trigger": dict(plugin=["inputtrigger"], include=["input", "trigger"], exclude=[]),
    "movement_modulator": dict(plugin=["movementmodulator"], include=["modulator"], exclude=[]),
    "down_but_not_out": dict(plugin=["downbutnotout", "dbno"], include=[], any_of=["downbutnotout", "dbno"], exclude=[]),
    "chair": dict(plugin=["chair", "seat"], include=[], any_of=["chair", "seat"], exclude=[]),
    "cinematic_sequence": dict(plugin=["cinematicsequence", "cinematic"], include=["cinematic"], exclude=[]),
    "prop_manipulator": dict(plugin=["propmanipulator"], include=["prop", "manipulator"], exclude=[]),
    "player_movement_settings": dict(plugin=["playermovementsettings", "movementsettings"], include=["movement", "settings"], exclude=["modulator"]),
    "trigger": dict(plugin=["trigger"], include=["trigger"], exclude=["input", "volume", "attribute"]),
})

# 25-room run layout from architectural_blueprints/MASTER_WIZARDING_BLUEPRINTS.md
# (room number, wing, world centre x, y, boss?)
ROOMS = [
    (1, "Greenhouse", -38500.0, -4500.0, False),
    (2, "Greenhouse", -30000.0, -4500.0, False),
    (3, "Greenhouse", -21500.0, -4500.0, False),
    (4, "Greenhouse", -38500.0, 4500.0, False),
    (5, "Greenhouse", -26000.0, 4500.0, True),
    (6, "PotionVaults", -68500.0, -4500.0, False),
    (7, "PotionVaults", -60000.0, -4500.0, False),
    (8, "PotionVaults", -51500.0, -4500.0, False),
    (9, "PotionVaults", -68500.0, 4500.0, False),
    (10, "PotionVaults", -56000.0, 4500.0, True),
    (11, "Library", -98500.0, -4500.0, False),
    (12, "Library", -90000.0, -4500.0, False),
    (13, "Library", -81500.0, -4500.0, False),
    (14, "Library", -98500.0, 4500.0, False),
    (15, "Library", -86000.0, 4500.0, True),
    (16, "Clocktower", -128500.0, -4500.0, False),
    (17, "Clocktower", -120000.0, -4500.0, False),
    (18, "Clocktower", -111500.0, -4500.0, False),
    (19, "Clocktower", -128500.0, 4500.0, False),
    (20, "Clocktower", -116000.0, 4500.0, True),
    (21, "DarkSanctum", -158500.0, -4500.0, False),
    (22, "DarkSanctum", -150000.0, -4500.0, False),
    (23, "DarkSanctum", -141500.0, -4500.0, False),
    (24, "DarkSanctum", -158500.0, 4500.0, False),
    (25, "DarkSanctum", -146000.0, 4500.0, True),
]
HOUSES = ["Emberfell", "Stormhollow", "Nightbriar", "Gildedroot"]
TRACKS = ["Shield", "ShardMagnet", "Damage", "Speed", "HP", "Luck", "Revival", "RuneInsight"]
# Starspire Assembly Hall origin (22000, 0) plus local room centres.
GH = (22000.0, 0.0)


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

    def G(lx, ly, zz=0.0):
        return P(GH[0] + lx, GH[1] + ly, zz)

    # ---- Academy Hub gatehouse: 4 player spawn pads (HUB-R1) ---------------
    pads = []
    existing_pads = sorted(placer.existing_of_kind("player_spawner"), key=describe)
    slots = [(-750.0, -6000.0), (-250.0, -6000.0), (250.0, -6000.0), (750.0, -6000.0)]
    for i in range(4):
        label = "WA_PlayerSpawn_%d" % (i + 1)
        aliases = ["Player %d Spawn Pad" % (i + 1), "Player Spawn Pad %d" % (i + 1)]
        found, _ = placer.find_existing([label] + aliases)
        if found is None and i < len(existing_pads) and existing_pads[i] not in pads:
            cand = existing_pads[i]
            pads.append(cand)
            placer.reused.append((label, describe(cand), "player_spawner"))
            log("EXISTS|%s|matched existing pad '%s'" % (label, describe(cand)))
            continue
        pads.append(placer.place("player_spawner", label, P(*slots[i]), yaw=90.0, aliases=aliases))
    A["PlayerSpawners"] = pads
    placer.place("billboard", "WA_Hub_WelcomeBillboard", P(0.0, -5200.0, 350.0), yaw=-90.0)

    # ---- Great Hall / Starspire Assembly Hall -------------------------------
    A["GrandHallTeleporter"] = placer.place("teleporter", "WA_GrandHallTeleporter", G(-4800.0, 0.0))
    A["StartRunButton"] = placer.place("button", "WA_StartRunButton", G(4600.0, 0.0), yaw=180.0)
    A["EscapePortal"] = placer.place("teleporter", "WA_EscapePortal", G(-4200.0, 600.0))

    # Four Houses on the Sorting Dais (GH-R3) plus Academy Choose and House menu.
    house_fields = ["HouseEmberfellButton", "HouseStormhollowButton", "HouseNightbriarButton", "HouseGildedrootButton"]
    for i, h in enumerate(HOUSES):
        x = 3600.0 + (i % 2) * 800.0
        y = -600.0 + (i // 2) * 1200.0
        A[house_fields[i]] = placer.place("button", "WA_House_%s_Button" % h, G(x, y))
        placer.place("billboard", "WA_House_%s_Banner" % h, G(x, y + 250.0, 350.0), yaw=180.0)
    A["AcademyChooseButton"] = placer.place("button", "WA_AcademyChooseButton", G(4000.0, 0.0))
    A["HouseMenuButton"] = placer.place("button", "WA_HouseMenuButton", G(4000.0, 900.0))
    A["SortingVFX"] = placer.place("vfx_spawner", "WA_SortingVFX", G(4000.0, 0.0, 200.0))
    A["SortingAudio"] = placer.place("audio_player", "WA_SortingAudio", G(4300.0, 300.0, 200.0))
    A["ChampionBannerVFX"] = placer.place("vfx_spawner", "WA_ChampionBannerVFX", G(-3500.0, -3400.0, 300.0))
    A["StarspireTrophyBillboard"] = placer.place("billboard", "WA_StarspireTrophyBillboard", G(-3500.0, -3400.0, 450.0))

    # ---- Bulk-buy upgrade lecterns (GH-R5): +1 / +5 / Max per track ---------
    one, five, mx, menu, lect = [], [], [], [], []
    for i, t in enumerate(TRACKS):
        x = -2600.0 + i * 750.0
        y = -3400.0
        one.append(placer.place("button", "WA_UpgradeOne_%d_%s" % (i, t), G(x, y)))
        five.append(placer.place("button", "WA_BulkFive_%d_%s" % (i, t), G(x - 200.0, y - 250.0)))
        mx.append(placer.place("button", "WA_BulkMax_%d_%s" % (i, t), G(x + 200.0, y - 250.0)))
        menu.append(placer.place("button", "WA_UpgradeMenu_%d_%s" % (i, t), G(x, y + 250.0)))
        lect.append(placer.place("billboard", "WA_LecternBillboard_%d_%s" % (i, t), G(x, y + 450.0, 300.0), yaw=-90.0))
    A["UpgradeOneButtons"] = one
    A["UpgradeFiveButtons"] = five
    A["UpgradeMaxButtons"] = mx
    A["UpgradeMenuButtons"] = menu
    A["LecternBillboards"] = lect

    # ---- Walk-in Daily Rewards Treasure Alcove (GH-R8) ----------------------
    A["ClaimZone"] = placer.place("mutator_zone", "WA_DailyRewards_ClaimZone", G(3500.0, 4000.0))
    A["DailyRewardVFX"] = placer.place("vfx_spawner", "WA_DailyRewards_VFX", G(3500.0, 4000.0, 100.0))
    A["DailyRewardAudio"] = placer.place("audio_player", "WA_DailyRewards_Audio", G(3800.0, 4000.0, 200.0))
    A["DailyStatusBillboard"] = placer.place("billboard", "WA_DailyRewards_Billboard", G(3500.0, 4600.0, 300.0), yaw=-90.0)
    A["DailyRewardHUD"] = placer.place("hud_message", "WA_DailyRewards_HUD", G(3200.0, 4000.0))

    # Portrait Gallery Lounge (GH-R4)
    A["LoungeChairs"] = [placer.place("chair", "WA_LoungeChair_%d" % (i + 1), G(-3000.0 + i * 420.0, 3400.0), yaw=90.0) for i in range(8)]
    A["EmotePedestalZone"] = placer.place("mutator_zone", "WA_EmotePedestalZone", G(-1500.0, 3000.0))
    A["EmotePedestalTrigger"] = placer.place("trigger", "WA_EmotePedestalTrigger", G(-1500.0, 3000.0))
    A["PedestalBillboard"] = placer.place("billboard", "WA_PedestalBillboard", G(-1500.0, 2800.0, 300.0))
    A["LoungeAudio"] = placer.place("audio_player", "WA_LoungeAudio", G(-1500.0, 3800.0, 300.0))
    A["EmoteBurstVFX"] = placer.place("vfx_spawner", "WA_EmoteBurstVFX", G(-1500.0, 3200.0, 150.0))
    A["EmoteChimeAudio"] = placer.place("audio_player", "WA_EmoteChimeAudio", G(-1200.0, 3200.0, 150.0))
    A["SeatGlowVFX"] = placer.place("vfx_spawner", "WA_SeatGlowVFX", G(-1800.0, 3400.0, 100.0))
    A["CinemaClips"] = [placer.place("cinematic_sequence", "WA_CinemaClip_%d" % (i + 1), G(-2600.0 + i * 1100.0, 4000.0, 300.0)) for i in range(3)]
    A["BossPreviewsButton"] = placer.place("button", "WA_BossPreviewsButton", G(-2400.0, 3000.0))
    A["HighlightsButton"] = placer.place("button", "WA_HighlightsButton", G(-1800.0, 3000.0))
    A["TipsButton"] = placer.place("button", "WA_TipsButton", G(-1200.0, 3000.0))
    A["NextClipButton"] = placer.place("button", "WA_NextClipButton", G(-600.0, 3000.0))
    A["PrevClipButton"] = placer.place("button", "WA_PrevClipButton", G(-3000.0, 3000.0))
    A["NowShowingBillboard"] = placer.place("billboard", "WA_NowShowingBillboard", G(-1500.0, 4100.0, 500.0), yaw=-90.0)
    A["TipBillboard"] = placer.place("billboard", "WA_TipBillboard", G(-500.0, 4100.0, 400.0), yaw=-90.0)

    # Enchanted Cauldron Nook (GH-R7)
    A["CauldronCrystalProps"] = placer.place("prop_manipulator", "WA_CauldronCrystalProps", G(3500.0, -3400.0))
    A["HitVFX"] = placer.place("vfx_spawner", "WA_Cauldron_HitVFX", G(3500.0, -3400.0, 150.0))
    A["SurgeVFX"] = placer.place("vfx_spawner", "WA_Cauldron_SurgeVFX", G(3700.0, -3400.0, 150.0))
    A["HitAudio"] = placer.place("audio_player", "WA_Cauldron_HitAudio", G(3300.0, -3400.0, 150.0))
    A["SurgeAudio"] = placer.place("audio_player", "WA_Cauldron_SurgeAudio", G(3500.0, -3700.0, 150.0))
    A["CounterBillboard"] = placer.place("billboard", "WA_Cauldron_CounterBillboard", G(3500.0, -3900.0, 300.0))

    # Rune Terminal (HUB-R5) and Supply Counter (HUB-R4)
    A["TerminalButton"] = placer.place("button", "WA_RuneTerminalButton", P(5500.0, 1500.0))
    A["SuccessAudio"] = placer.place("audio_player", "WA_RuneTerminal_SuccessAudio", P(5300.0, 1500.0, 150.0))
    A["ErrorAudio"] = placer.place("audio_player", "WA_RuneTerminal_ErrorAudio", P(5700.0, 1500.0, 150.0))
    A["RewardHUD"] = placer.place("hud_message", "WA_RuneTerminal_RewardHUD", P(5500.0, 1800.0))
    A["LockoutHUD"] = placer.place("hud_message", "WA_RuneTerminal_LockoutHUD", P(5500.0, 1200.0))
    A["OpenShopButton"] = placer.place("button", "WA_SupplyCounter_OpenShopButton", P(-5500.0, 1500.0))

    # Manager support devices
    A["HouseWandGranters"] = [placer.place("item_granter", "WA_HouseWandGranter_%d_%s" % (i, h), P(-6000.0 + i * 300.0, -2500.0)) for i, h in enumerate(HOUSES)]
    A["FallbackStarterWeapon"] = placer.place("item_granter", "WA_FallbackStarterWeapon", P(-4800.0, -2500.0))
    A["CodeWandGranters"] = [placer.place("item_granter", "WA_CodeWandGranter_%d" % (i + 1), P(-6000.0 + i * 300.0, -2900.0)) for i in range(4)]
    A["InventoryClearer"] = placer.place("item_remover", "WA_InventoryClearer", P(-4500.0, -2500.0))
    A["EliminationWeaponDrops"] = [placer.place("item_spawner", "WA_EliminationWeaponDrop_%d" % (i + 1), P(-3000.0 + i * 300.0, 500.0)) for i in range(2)]
    A["EliminationSupplyDrops"] = [placer.place("item_spawner", "WA_EliminationSupplyDrop_%d" % (i + 1), P(-3000.0 + i * 300.0, 900.0)) for i in range(2)]
    A["RoomClearWeaponGranter"] = placer.place("item_granter", "WA_RoomClearWeaponGranter", P(-2200.0, 500.0))
    A["RoomClearSupplyGranter"] = placer.place("item_granter", "WA_RoomClearSupplyGranter", P(-2200.0, 900.0))
    A["BossLootGranter"] = placer.place("item_granter", "WA_BossLootGranter", P(-1900.0, 500.0))
    A["AmmoGranter"] = placer.place("item_granter", "WA_AmmoGranter", P(-1900.0, 900.0))
    A["PlayerSpeedModulator"] = placer.place("movement_modulator", "WA_PlayerSpeedModulator", P(2000.0, 500.0))
    A["EnemySpeedModulator"] = placer.place("movement_modulator", "WA_EnemySpeedModulator", P(2300.0, 500.0))
    A["FeatherlightSettings"] = placer.place("player_movement_settings", "WA_FeatherlightSettings", P(2600.0, 500.0))
    A["SafeLandingSettings"] = placer.place("player_movement_settings", "WA_SafeLandingSettings", P(2900.0, 500.0))
    A["CastSpellInput"] = placer.place("input_trigger", "WA_CastSpellInput", P(2000.0, 900.0))
    A["DashInput"] = placer.place("input_trigger", "WA_DashInput", P(2300.0, 900.0))
    A["RunMenuInput"] = placer.place("input_trigger", "WA_RunMenuInput", P(2600.0, 900.0))
    A["StatusHUD"] = placer.place("hud_message", "WA_StatusHUD", P(2900.0, 900.0))
    A["MilestoneHUD"] = placer.place("hud_message", "WA_MilestoneHUD", P(3200.0, 900.0))
    A["DBNODevice"] = placer.place("down_but_not_out", "WA_DownButNotOut", P(3200.0, 500.0))
    A["ComboHUD"] = placer.place("hud_message", "WA_ComboHUD", P(3500.0, 900.0))
    A["ComboAudio"] = placer.place("audio_player", "WA_ComboAudio", P(3500.0, 500.0))
    A["ComboVFX"] = [placer.place("vfx_spawner", "WA_ComboVFX_%d" % (i + 1), P(3800.0 + i * 300.0, 500.0, 150.0)) for i in range(3)]

    # ---- Spell Trial Arenas (25 rooms) and Boss Arenas ----------------------
    entrances, spawners, guards, centers, locks, hazards = [], [], [], [], [], []
    boss_spawners, boss_adds, plaques, wards, covers = [], [], [], [], []
    normal_i = 0
    for num, wing, rx, ry, boss in ROOMS:
        tag = "WA_RUN%02d_%s" % (num, wing)
        entrances.append(placer.place("teleporter", tag + "_Entrance", P(rx, ry - 1100.0)))
        centers.append(placer.place("mutator_zone", tag + "_Center", P(rx, ry)))
        locks.append(placer.place("lock", tag + "_ExitLock", P(rx, ry + 1300.0)))
        hazards.append(placer.place("damage_volume", tag + "_Hazard", P(rx + 1200.0, ry - 900.0)))
        if not boss:
            normal_i += 1
            spawners.append(placer.place("creature_spawner", tag + "_CreatureSpawner", P(rx, ry + 900.0)))
            guards.append(placer.place("guard_spawner", tag + "_GuardSpawner", P(rx + 900.0, ry + 900.0)))
        else:
            boss_spawners.append(placer.place("creature_spawner", tag + "_BossArena_BossSpawner", P(rx, ry + 1200.0)))
            boss_adds.append(placer.place("creature_spawner", tag + "_BossArena_AddSpawner", P(rx - 1400.0, ry + 1200.0)))
            plaques.append(placer.place("billboard", tag + "_MilestonePlaque", P(rx, ry - 1500.0, 350.0), yaw=90.0))
            for c, (cx, cy) in enumerate([(-1800.0, -1400.0), (1800.0, -1400.0), (-1800.0, 1400.0), (1800.0, 1400.0)]):
                covers.append(placer.place("mutator_zone", tag + "_BossCover_%d" % (c + 1), P(rx + cx, ry + cy)))
            if num == 25:
                A["SerpentSpawner"] = placer.place("creature_spawner", tag + "_BossArena_SerpentSpawner", P(rx + 1400.0, ry + 1200.0))
                for wdi, (wx, wy) in enumerate([(-2000.0, 0.0), (2000.0, 0.0), (0.0, 2000.0)]):
                    wards.append(placer.place("prop_manipulator", tag + "_WardCrystal_%d" % (wdi + 1), P(rx + wx, ry + wy)))
    A["RoomEntrances"] = entrances
    A["RoomSpawners"] = spawners
    A["RoomGuardSpawners"] = guards
    A["RoomCenters"] = centers
    A["RoomExitLocks"] = locks
    A["RoomHazards"] = hazards
    A["BossSpawners"] = boss_spawners
    A["BossAddSpawners"] = boss_adds
    A["MilestonePlaques"] = plaques
    A["WardCrystals"] = wards
    A["BossCoverZones"] = covers
    return A


VERSE_DEVICES = {
    "wizarding_roguelike_manager": ["wizarding_roguelike_manager"],
    "daily_rewards_device": ["daily_rewards_device"],
    "academy_in_island_shop": ["academy_in_island_shop"],
    "academy_code_terminal": ["academy_code_terminal"],
    "cauldron_crystal_miner": ["cauldron_crystal_miner"],
    "grand_hall_cinema": ["grand_hall_cinema"],
    "spell_synergy_controller": ["spell_synergy_controller"],
}
VERSE_SPOTS = {
    "wizarding_roguelike_manager": (22000.0, 300.0),
    "daily_rewards_device": (25500.0, 3700.0),
    "academy_in_island_shop": (-5500.0, 1800.0),
    "academy_code_terminal": (5500.0, 1800.0),
    "cauldron_crystal_miner": (25500.0, -3100.0),
    "grand_hall_cinema": (20500.0, 3400.0),
    "spell_synergy_controller": (22300.0, 300.0),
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


_WA_VERSE_CACHE = {}


def ensure_verse_device(placer, name, hx, hy, z):
    a = placer.find_verse_device(VERSE_DEVICES[name], [name, "WA_Verse_" + name])
    if a is not None:
        log("VERSE_DEVICE_FOUND|%s|%s" % (name, describe(a)))
        return a
    if not _WA_VERSE_CACHE:
        cls_map, dbg = discover_verse_classes(list(VERSE_DEVICES.keys()), ("Wizarding", "WizardingAcademy", "Academy"))
        _WA_VERSE_CACHE["classes"] = cls_map
        _WA_VERSE_CACHE["debug"] = dbg
    cls = _WA_VERSE_CACHE.get("classes", {}).get(name)
    dx, dy = VERSE_SPOTS[name]
    loc = unreal.Vector(hx + dx, hy + dy, z)
    if cls is not None:
        try:
            actor = placer.sub.spawn_actor_from_class(cls, loc)
            if actor:
                label = "WA_Verse_" + name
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

    M = "wizarding_roguelike_manager"
    m = V[M]
    for prop in ["RoomEntrances", "GrandHallTeleporter", "RoomSpawners", "RoomGuardSpawners", "BossSpawners",
                 "BossAddSpawners", "SerpentSpawner", "WardCrystals", "BossCoverZones", "RoomCenters",
                 "RoomExitLocks", "RoomHazards", "DBNODevice", "EscapePortal",
                 "HouseEmberfellButton", "HouseStormhollowButton", "HouseNightbriarButton", "HouseGildedrootButton",
                 "AcademyChooseButton", "HouseMenuButton", "StarspireTrophyBillboard", "SortingVFX", "SortingAudio",
                 "ChampionBannerVFX", "StartRunButton", "UpgradeOneButtons", "UpgradeFiveButtons", "UpgradeMaxButtons",
                 "UpgradeMenuButtons", "LecternBillboards", "HouseWandGranters", "FallbackStarterWeapon",
                 "CodeWandGranters", "InventoryClearer", "EliminationWeaponDrops", "EliminationSupplyDrops",
                 "RoomClearWeaponGranter", "RoomClearSupplyGranter", "BossLootGranter", "AmmoGranter",
                 "PlayerSpeedModulator", "EnemySpeedModulator", "FeatherlightSettings", "SafeLandingSettings",
                 "CastSpellInput", "DashInput", "RunMenuInput", "StatusHUD", "MilestoneHUD"]:
        w.wire(m, M, prop, A.get(prop))
    w.wire(m, M, "Shop", V["academy_in_island_shop"])
    w.wire(m, M, "CodeTerminal", V["academy_code_terminal"])
    w.wire(m, M, "CauldronMiner", V["cauldron_crystal_miner"])
    w.wire(m, M, "SynergyController", V["spell_synergy_controller"])

    K = "academy_code_terminal"
    for prop in ["TerminalButton", "MilestonePlaques", "SuccessAudio", "ErrorAudio", "RewardHUD", "LockoutHUD"]:
        w.wire(V[K], K, prop, A.get(prop))
    w.wire(V[K], K, "LoungeCinema", V["grand_hall_cinema"])

    D = "daily_rewards_device"
    for prop, key in [("ClaimZone", "ClaimZone"), ("RewardVFX", "DailyRewardVFX"), ("RewardAudio", "DailyRewardAudio"),
                      ("StatusBillboard", "DailyStatusBillboard"), ("RewardHUD", "DailyRewardHUD")]:
        w.wire(V[D], D, prop, A.get(key))
    w.wire(V[D], D, "Manager", m)

    C = "grand_hall_cinema"
    for prop in ["LoungeChairs", "EmotePedestalZone", "EmotePedestalTrigger", "PedestalBillboard", "LoungeAudio",
                 "EmoteBurstVFX", "EmoteChimeAudio", "SeatGlowVFX", "CinemaClips", "BossPreviewsButton",
                 "HighlightsButton", "TipsButton", "NextClipButton", "PrevClipButton", "NowShowingBillboard", "TipBillboard"]:
        w.wire(V[C], C, prop, A.get(prop))

    L = "cauldron_crystal_miner"
    for prop in ["CauldronCrystalProps", "HitVFX", "SurgeVFX", "HitAudio", "SurgeAudio", "CounterBillboard"]:
        w.wire(V[L], L, prop, A.get(prop))

    S = "spell_synergy_controller"
    for prop in ["ComboHUD", "ComboAudio", "ComboVFX"]:
        w.wire(V[S], S, prop, A.get(prop))

    H = "academy_in_island_shop"
    w.wire(V[H], H, "OpenShopButton", A.get("OpenShopButton"))
    return w, V


SETTINGS_NOTES = [
    "Creature and guard spawners: start disabled, spawn on enable, short spawn timers; disabling must not remove living enemies.",
    "Boss spawners: one dedicated spawner per boss; never reuse a boss spawner as an add spawner.",
    "Item granters: grant on Verse request, unlimited uses. Item spawners: no visible item at start, no automatic respawn.",
    "Daily ClaimZone Mutator Zone: cover the GH-R8 alcove floor so walking in claims the reward.",
    "Ward crystal Prop Manipulators: attach each to one destructible ward crystal in Room 25.",
    "Island: max 5 players, Down But Not Out on, persistence on, respawn about 3 seconds.",
    "Shop stays disabled for launch (ShopEnabled = false).",
    "Upgrade array order: 0 Shield, 1 Shard Magnet, 2 Damage, 3 Speed, 4 HP, 5 Luck, 6 Revival, 7 Rune Insight.",
]


def write_report(placer, w, V, planned, error=None):
    lines = ["WIZARDING ACADEMY - FULL ISLAND ASSEMBLY REPORT", ""]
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
        with unreal.ScopedEditorTransaction("Assemble Wizarding Academy"):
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
                "WA_V2_STATUS_SUMMARY",
                "TOTAL_ACTORS=%d" % len(all_a),
                "PLACED=%d REUSED=%d FAILED=%d" % (len(placer.placed), len(placer.reused), len(placer.failed)),
                "WIRED=%d MANUAL=%d" % (len(w.wired), len(w.manual)),
                "VERSE_FOUND=%d/%d" % (sum(1 for v in V.values() if v is not None), len(VERSE_DEVICES)),
                "VERSE_KEYS=" + ",".join("%s:%s" % (k, "OK" if V.get(k) else "MISSING") for k in VERSE_DEVICES),
                "ISLAND_SETTINGS=" + is_info,
                "CLEANED_DISALLOWED=%d" % len(cleaned),
                "VERSE_DEBUG=" + " | ".join(_WA_VERSE_CACHE.get("debug", [])[:10]),
            ]
            for line in summary:
                log(line)
            with open(r"C:\Users\user\wa_v2_status.txt", "w", encoding="utf-8") as sf:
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
    print("WA_FULL_ASSEMBLY_DONE")


main()
