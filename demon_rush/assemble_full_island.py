r"""
Demon Rush Endless V2 - full island assembly for the UEFN editor (Python).

Run inside UEFN: Tools > Execute Python Script, or from the Python console:
    exec(open(r"C:\Users\user\dr_assemble_full_island.py").read())

- Resolves every Creative device class from C:\Users\user\uefn_crd_catalog.txt
  (/CRD_* plugin paths, with fallback matching, then uefn_device_catalog.txt,
  then a live asset-registry scan).
- Reuses actors already in the level by label, so reruns never duplicate.
- Places the Lobby / Records Hall, the Intermission Plaza (perk draft, mythic
  and supply vendors, ally hire, Cursed Tiger statue, vending benches), five
  encounter districts and the Final Boss arena, each with demon spawners,
  arrival teleporter, perk shrine, Honmoon heal / shield stations, drop item
  spawners and storm controllers + beacons, inside one
  unreal.ScopedEditorTransaction.
- Finds the placed Verse devices (demon_rush_wave_manager, honmoon_storm_director,
  stackable_perk_engine, demon_rush_vending_and_allies, dr_vend_controller,
  dr_tiger_controller, dr_rank_progression, dr_mini_controller) and fills every
  empty @editable device property that UEFN exposes to Python.
- Writes C:\Users\user\dr_full_assembly_report.txt.

Layout (cm): lobby at the origin, plaza 120 m north, districts 1-5 in a row
300 m apart starting 1000 m east (matching the arenas 1-3 spatial spec), boss
arena 300 m beyond district 5. Device floors use the height of existing player
spawn pads.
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

REPORT_PATH = r"C:\Users\user\dr_full_assembly_report.txt"
PREFIX = "DemonRush"

DISTRICTS = [
    (0, "NeonSubwayPlaza", 100000.0, 0.0),
    (1, "RooftopConcertStage", 130000.0, 0.0),
    (2, "AncientShrineCourtyard", 160000.0, 0.0),
    (3, "Encounter4", 190000.0, 0.0),
    (4, "Encounter5", 220000.0, 0.0),
]
BOSS = (5, "FinalBossArena", 250000.0, 0.0)
PLAZA = (0.0, 12000.0)


def build(placer):
    A = {}
    z = placer.detect_floor()

    def P(x, y, zz=0.0):
        return (x, y, z + zz)

    # ---- Lobby / Records Hall ---------------------------------------------
    pads = []
    existing_pads = sorted(placer.existing_of_kind("player_spawner"), key=describe)
    for i in range(4):
        label = "DR_Lobby_PlayerSpawner_%d" % (i + 1)
        found, _ = placer.find_existing([label, "Player %d Spawn Pad" % (i + 1)])
        if found is None and i < len(existing_pads) and existing_pads[i] not in pads:
            pads.append(existing_pads[i])
            placer.reused.append((label, describe(existing_pads[i]), "player_spawner"))
            log("EXISTS|%s|matched existing pad '%s'" % (label, describe(existing_pads[i])))
            continue
        pads.append(placer.place("player_spawner", label, P(-600.0 + i * 400.0, -800.0), yaw=90.0,
                                 aliases=["Player %d Spawn Pad" % (i + 1)]))
    A["PlayerSpawners"] = pads
    A["StartRunButton"] = placer.place("button", "DR_Lobby_StartRunButton", P(0.0, 0.0))
    A["LobbyTeleporter"] = placer.place("teleporter", "DR_Lobby_LobbyTeleporter", P(0.0, -400.0))
    A["PlayerEliminations"] = placer.place("elimination_manager", "DR_Lobby_PlayerEliminations", P(-1500.0, -800.0))
    A["BestScoreBillboard"] = placer.place("billboard", "DR_Lobby_BestScoreBillboard", P(-800.0, 800.0, 300.0), yaw=-90.0)
    A["BestWaveBillboard"] = placer.place("billboard", "DR_Lobby_BestWaveBillboard", P(0.0, 800.0, 300.0), yaw=-90.0)
    A["LongestSurvivalBillboard"] = placer.place("billboard", "DR_Lobby_LongestSurvivalBillboard", P(800.0, 800.0, 300.0), yaw=-90.0)
    A["ScoreBoard"] = placer.place("score_manager", "DR_ScoreBoard", P(-1800.0, 0.0))
    A["VictoryAccolade"] = placer.place("accolades", "DR_VictoryAccolade", P(-1800.0, 400.0))
    A["WaveAudio"] = placer.place("audio_player", "DR_WaveAudio", P(1800.0, 0.0))
    A["AnnounceHUD"] = placer.place("hud_message", "DR_AnnounceHUD", P(1800.0, 400.0))
    A["StatusHUD"] = placer.place("hud_message", "DR_StatusHUD", P(1800.0, 800.0))
    A["ResultsHUD"] = placer.place("hud_message", "DR_ResultsHUD", P(1800.0, 1200.0))
    A["StationHUD"] = placer.place("hud_message", "DR_StationHUD", P(-1800.0, 800.0))

    # Ranks
    for prop in ["dr_rank_ProgressHUD", "dr_rank_CombatHUD", "dr_rank_SupportHUD", "dr_rank_LevelUpHUD", "dr_rank_NoticeHUD"]:
        A[prop] = [placer.place("hud_message", "DR_Rank_%s" % prop.replace("dr_rank_", ""), P(-2400.0, -400.0 + 300.0 * len(A)))]
    A["dr_rank_RankTrackers"] = [placer.place("tracker", "DR_Rank_RankTracker", P(-2400.0, 1200.0))]
    A["dr_rank_XPTrackers"] = [placer.place("tracker", "DR_Rank_XPTracker", P(-2400.0, 1500.0))]
    A["dr_rank_LobbyBillboards"] = [placer.place("billboard", "DR_Rank_LobbyBillboard", P(1600.0, 800.0, 300.0), yaw=-90.0)]
    A["dr_rank_DetailsButtons"] = [placer.place("button", "DR_Rank_DetailsButton", P(1600.0, 500.0))]
    A["dr_rank_StartingAmmoGranters"] = [placer.place("item_granter", "DR_Rank_StartingAmmoGranter_%d" % i, P(-2800.0, -600.0 + i * 250.0)) for i in range(4)]
    A["dr_rank_StartingShardGranters"] = [placer.place("item_granter", "DR_Rank_StartingShardGranter_%d" % i, P(-3100.0, -600.0 + i * 250.0)) for i in range(4)]
    A["dr_rank_AmmoDripGranters"] = [placer.place("item_granter", "DR_Rank_AmmoDripGranter", P(-3400.0, -600.0))]

    # ---- Intermission Plaza -------------------------------------------------
    px, py = PLAZA
    A["PerkChoiceButtons"] = [placer.place("button", "DR_Plaza_PerkChoice_%d" % (i + 1), P(px - 600.0 + i * 400.0, py), yaw=-90.0) for i in range(4)]
    A["RerollButton"] = placer.place("button", "DR_Plaza_RerollButton", P(px + 1200.0, py), yaw=-90.0)
    A["DropPerkButton"] = placer.place("button", "DR_Plaza_DropPerkButton", P(px + 1600.0, py), yaw=-90.0)
    A["ClaimDroppedPerkButton"] = placer.place("button", "DR_Plaza_ClaimDroppedPerkButton", P(px + 2000.0, py), yaw=-90.0)
    A["ShowBuildButton"] = placer.place("button", "DR_Plaza_ShowBuildButton", P(px + 2400.0, py), yaw=-90.0)
    A["PerkDraftPopups"] = [placer.place("popup_dialog", "DR_PerkDraftPopup_Player%d" % (i + 1), P(px - 600.0 + i * 300.0, py + 600.0)) for i in range(4)]
    A["DraftHUD"] = placer.place("hud_message", "DR_DraftHUD", P(px, py + 900.0))
    A["PerkHUD"] = placer.place("hud_message", "DR_PerkHUD", P(px + 300.0, py + 900.0))
    A["SynergyHUD"] = placer.place("hud_message", "DR_SynergyHUD", P(px + 600.0, py + 900.0))
    A["PerkAudio"] = placer.place("audio_player", "DR_PerkAudio", P(px + 900.0, py + 900.0))
    A["SynergyVFX"] = placer.place("vfx_spawner", "DR_SynergyVFX", P(px, py, 200.0))
    A["MovementTierSettings"] = [placer.place("player_movement_settings", "DR_MovementTierSettings_%d" % i, P(px - 2000.0, py + i * 250.0)) for i in range(6)]
    A["SpeedModulator"] = placer.place("movement_modulator", "DR_SpeedModulator", P(px - 2400.0, py))
    A["DamageAmplifier"] = placer.place("damage_amplifier", "DR_DamageAmplifier", P(px - 2400.0, py + 300.0))

    mythics = ["RumiSword", "ZoeyBubbleShield", "MiraRamyeon", "TigerMask"]
    A["MythicGranters"] = [placer.place("item_granter", "DR_Plaza_MythicGranter_%d_%s" % (i, n), P(px - 2400.0 + i * 400.0, py - 1200.0)) for i, n in enumerate(mythics)]
    A["MythicBuyButtons"] = [placer.place("button", "DR_Plaza_MythicBuy_%d_%s" % (i, n), P(px - 2400.0 + i * 400.0, py - 1500.0), yaw=90.0) for i, n in enumerate(mythics)]
    supplies = ["ShieldPotion", "AmmoCrate", "LaunchPad", "WeaponUpgrade"]
    A["SupplyGranters"] = [placer.place("item_granter", "DR_Plaza_SupplyGranter_%d_%s" % (i, n), P(px - 400.0 + i * 400.0, py - 1200.0)) for i, n in enumerate(supplies)]
    A["SupplyBuyButtons"] = [placer.place("button", "DR_Plaza_SupplyBuy_%d_%s" % (i, n), P(px - 400.0 + i * 400.0, py - 1500.0), yaw=90.0) for i, n in enumerate(supplies)]
    allies = ["Rumi", "Mira", "Zoey"]
    A["AllySpawners"] = [placer.place("guard_spawner", "DR_Plaza_AllySpawner_%d_%s" % (i, n), P(px + 1600.0 + i * 500.0, py - 1200.0)) for i, n in enumerate(allies)]
    A["AllyHireButtons"] = [placer.place("button", "DR_Plaza_AllyHire_%d_%s" % (i, n), P(px + 1600.0 + i * 500.0, py - 1500.0), yaw=90.0) for i, n in enumerate(allies)]
    A["DisplayVendingMachines"] = [placer.place("vending_machine", "DR_Plaza_DisplayVending_%d" % (i + 1), P(px - 2800.0, py - 1200.0 + i * 400.0)) for i in range(2)]
    A["ShopHUD"] = placer.place("hud_message", "DR_ShopHUD", P(px + 3000.0, py - 1200.0))
    A["ShopBillboard"] = placer.place("billboard", "DR_ShopBillboard", P(px + 3000.0, py - 1600.0, 300.0), yaw=90.0)
    A["PurchaseAudio"] = placer.place("audio_player", "DR_PurchaseAudio", P(px + 3300.0, py - 1200.0))
    A["AllyHiredVFX"] = placer.place("vfx_spawner", "DR_AllyHiredVFX", P(px + 2100.0, py - 1200.0, 150.0))

    # Cursed Tiger statue
    tx, ty = px + 3600.0, py + 400.0
    A["dr_tiger_statue"] = placer.place("conditional_button", "DR_Tiger_Statue", P(tx, ty))
    A["dr_tiger_tier_buttons"] = [placer.place("conditional_button", "DR_Tiger_Tier_%d" % (i + 1), P(tx - 800.0 + i * 400.0, ty - 500.0), yaw=90.0) for i in range(5)]
    A["dr_tiger_confirm"] = placer.place("conditional_button", "DR_Tiger_Confirm", P(tx + 1400.0, ty - 500.0), yaw=90.0)
    A["dr_tiger_cancel"] = placer.place("conditional_button", "DR_Tiger_Cancel", P(tx + 1800.0, ty - 500.0), yaw=90.0)
    A["dr_tiger_reset"] = placer.place("conditional_button", "DR_Tiger_Reset", P(tx + 2200.0, ty - 500.0), yaw=90.0)
    A["dr_tiger_hud"] = [placer.place("hud_message", "DR_Tiger_HUD", P(tx, ty + 400.0))]
    A["dr_tiger_billboard"] = [placer.place("billboard", "DR_Tiger_Billboard", P(tx, ty + 300.0, 350.0), yaw=-90.0)]
    A["dr_tiger_locked_vfx"] = [placer.place("vfx_spawner", "DR_Tiger_LockedVFX", P(tx - 200.0, ty, 200.0))]
    A["dr_tiger_ready_vfx"] = [placer.place("vfx_spawner", "DR_Tiger_ReadyVFX", P(tx + 200.0, ty, 200.0))]
    A["dr_tiger_tier_vfx"] = [placer.place("vfx_spawner", "DR_Tiger_TierVFX_%d" % (i + 1), P(tx - 800.0 + i * 400.0, ty - 500.0, 250.0)) for i in range(5)]
    A["dr_tiger_vote_vfx"] = [placer.place("vfx_spawner", "DR_Tiger_VoteVFX", P(tx, ty - 300.0, 200.0))]
    A["dr_tiger_confirm_vfx"] = [placer.place("vfx_spawner", "DR_Tiger_ConfirmVFX", P(tx + 1400.0, ty - 500.0, 250.0))]
    A["dr_tiger_tier_audio"] = [placer.place("audio_player", "DR_Tiger_TierAudio_%d" % (i + 1), P(tx - 800.0 + i * 400.0, ty - 800.0)) for i in range(5)]

    # Vending bench controller devices (upgrade bench in plaza)
    A["dr_vend_upgrade_buttons"] = [placer.place("button", "DR_Vend_UpgradeBenchButton_Plaza", P(px - 1200.0, py - 2000.0), yaw=90.0)]
    A["dr_vend_inspect_buttons"] = [placer.place("button", "DR_Vend_InspectButton_Plaza", P(px - 800.0, py - 2000.0), yaw=90.0)]
    A["dr_vend_detectors"] = [placer.place("conditional_button", "DR_Vend_Detector_%d" % (i + 1), P(px - 400.0 + i * 300.0, py - 2000.0), yaw=90.0) for i in range(3)]
    A["dr_vend_granters"] = [placer.place("item_granter", "DR_Vend_RarityGranter_%d" % (i + 1), P(px - 1200.0 + i * 300.0, py - 2400.0)) for i in range(5)]
    A["dr_vend_removers"] = [placer.place("item_remover", "DR_Vend_RarityRemover_%d" % (i + 1), P(px + 400.0 + i * 300.0, py - 2400.0)) for i in range(5)]
    A["dr_vend_ammo"] = [placer.place("item_granter", "DR_Vend_AmmoGranter", P(px + 2000.0, py - 2400.0))]
    A["dr_vend_item_granters"] = [placer.place("item_granter", "DR_Vend_ItemGranter_%d" % i, P(px + 2400.0 + i * 300.0, py - 2400.0)) for i in range(9)]
    A["dr_vend_mythic_detectors"] = [placer.place("conditional_button", "DR_Vend_MythicDetector", P(px + 1000.0, py - 2000.0), yaw=90.0)]
    A["dr_vend_cleanup_removers"] = [placer.place("item_remover", "DR_Vend_CleanupRemover_%d" % (i + 1), P(px + 1400.0 + i * 300.0, py - 2000.0)) for i in range(3)]
    A["dr_vend_hud"] = [placer.place("hud_message", "DR_Vend_HUD", P(px + 2400.0, py - 2000.0))]

    # ---- Districts 1-5 + boss arena ----------------------------------------
    arenas = DISTRICTS + [BOSS]
    tele = []
    roles = {k: [] for k in ["BasicDemonSpawners", "SmallDemonSpawners", "ShieldDemonSpawners", "PoisonDemonSpawners",
                             "RangedDemonSpawners", "IceDemonSpawners", "OgreSpawners", "ExplodingOgreSpawners",
                             "PoisonOgreSpawners", "MegaOgreSpawners", "MegaLootOgreSpawners"]}
    managers, drops, shrines_b, shrines_t, heal, shield = [], [], [], [], [], []
    vend_machines, vend_buttons, vend_boards, vend_upgrade = [], [], [], []
    hold, slow, shrink, expand = [], [], [], []
    beacons = []
    for idx, name, ax, ay in arenas:
        tag = "DR_Arena%d_%s" % (idx + 1 if idx < 5 else 6, name) if idx < 5 else "DR_Boss_%s" % name
        tele.append(placer.place("teleporter", "%s_Arrival_ArenaTeleporters[%d]" % (tag, idx), P(ax, ay - 3500.0)))
        managers.append(placer.place("creature_manager", "%s_DemonManager" % tag, P(ax, ay + 3500.0)))
        if idx < 5:
            ring = [("BasicDemonSpawners", "Basic", -2500.0, 2000.0), ("BasicDemonSpawners", "Basic2", 2500.0, 2000.0),
                    ("SmallDemonSpawners", "Small", -2500.0, -2000.0), ("ShieldDemonSpawners", "Shield", 2500.0, -2000.0),
                    ("PoisonDemonSpawners", "Poison", 0.0, 2800.0), ("RangedDemonSpawners", "Ranged", -3200.0, 0.0),
                    ("IceDemonSpawners", "Ice", 3200.0, 0.0), ("OgreSpawners", "Ogre", 0.0, -2800.0),
                    ("ExplodingOgreSpawners", "ExplodingOgre", 1800.0, 2800.0), ("PoisonOgreSpawners", "PoisonOgre", -1800.0, 2800.0)]
            for role, nm, ox, oy in ring:
                roles[role].append(placer.place("creature_spawner", "%s_DemonSpawner_%s" % (tag, nm), P(ax + ox, ay + oy)))
        else:
            roles["MegaOgreSpawners"].append(placer.place("creature_spawner", "%s_MegaOgre_FinalBoss_MegaOgreSpawners[0]" % tag, P(ax, ay + 1500.0)))
            roles["MegaOgreSpawners"].append(placer.place("creature_spawner", "%s_MegaOgre_2" % tag, P(ax + 2000.0, ay + 1500.0)))
            roles["MegaLootOgreSpawners"].append(placer.place("creature_spawner", "%s_MegaLootOgre" % tag, P(ax - 2000.0, ay + 1500.0)))
            for role, nm, ox, oy in [("BasicDemonSpawners", "Basic", -2500.0, -1500.0), ("BasicDemonSpawners", "Basic2", 2500.0, -1500.0),
                                     ("ShieldDemonSpawners", "Shield", -3000.0, 500.0), ("RangedDemonSpawners", "Ranged", 3000.0, 500.0)]:
                roles[role].append(placer.place("creature_spawner", "%s_DemonSpawner_%s" % (tag, nm), P(ax + ox, ay + oy)))
        drops.append(placer.place("item_spawner", "%s_DropItemSpawner" % tag, P(ax + 800.0, ay - 800.0)))
        shrines_b.append(placer.place("button", "%s_PerkShrineButton" % tag, P(ax - 4200.0, ay - 3500.0)))
        shrines_t.append(placer.place("trigger", "%s_PerkShrineTrigger" % tag, P(ax - 4200.0, ay - 3200.0)))
        heal.append(placer.place("button", "%s_HonmoonHealButton" % tag, P(ax + 4200.0, ay - 3500.0)))
        shield.append(placer.place("button", "%s_HonmoonShieldButton" % tag, P(ax + 4600.0, ay - 3500.0)))
        for m in range(2):
            vend_machines.append(placer.place("vending_machine", "%s_VendingMachine_%d" % (tag, m + 1), P(ax - 4600.0 + m * 400.0, ay + 3500.0)))
            vend_buttons.append(placer.place("button", "%s_VendingButton_%d" % (tag, m + 1), P(ax - 4600.0 + m * 400.0, ay + 3200.0), yaw=-90.0))
        vend_boards.append(placer.place("billboard", "%s_VendingBillboard" % tag, P(ax - 4400.0, ay + 3800.0, 300.0), yaw=-90.0))
        if idx < 5:
            vend_upgrade.append(placer.place("button", "%s_UpgradeBenchButton" % tag, P(ax - 3800.0, ay + 3200.0), yaw=-90.0))
        hold.append(placer.place("advanced_storm_controller", "%s_Storm_Hold" % tag, P(ax, ay, 800.0)))
        slow.append(placer.place("advanced_storm_controller", "%s_Storm_SlowMove" % tag, P(ax + 300.0, ay, 800.0)))
        shrink.append(placer.place("advanced_storm_controller", "%s_Storm_Shrink" % tag, P(ax - 300.0, ay, 800.0)))
        expand.append(placer.place("advanced_storm_controller", "%s_Storm_Expand" % tag, P(ax, ay + 300.0, 800.0)))
        beacons.append(placer.place("advanced_storm_beacon", "%s_StormBeacon_Center" % tag, P(ax, ay)))
        for b, (ox, oy) in enumerate([(2000.0, 0.0), (-2000.0, 0.0), (0.0, 2000.0)]):
            beacons.append(placer.place("advanced_storm_beacon", "%s_StormBeacon_Path%d" % (tag, b + 1), P(ax + ox, ay + oy)))
        placer.place("barrier", "%s_ExitBarrier" % tag, P(ax, ay + 4800.0))
    A["ArenaTeleporters"] = tele
    A.update(roles)
    A["DemonManagers"] = managers
    A["DropItemSpawners"] = drops
    A["PerkShrineButtons"] = shrines_b
    A["PerkShrineTriggers"] = shrines_t
    A["HonmoonHealButtons"] = heal
    A["HonmoonShieldButtons"] = shield
    A["dr_vend_machines"] = vend_machines
    A["dr_vend_buttons"] = vend_buttons
    A["dr_vend_billboards"] = vend_boards
    A["dr_vend_upgrade_buttons"] = A["dr_vend_upgrade_buttons"] + vend_upgrade
    A["HoldStorms"] = hold
    A["SlowMoveStorms"] = slow
    A["ShrinkStorms"] = shrink
    A["ExpandStorms"] = expand
    A["StormBeacons"] = beacons
    A["IntermissionStorm"] = placer.place("basic_storm_controller", "DR_Plaza_IntermissionStorm", P(px, py, 800.0))
    A["StormHUD"] = placer.place("hud_message", "DR_StormHUD", P(px + 1200.0, py + 900.0))
    A["StormAudio"] = placer.place("audio_player", "DR_StormAudio", P(px + 1500.0, py + 900.0))
    A["StormShiftVFX"] = placer.place("vfx_spawner", "DR_StormShiftVFX", P(px, py + 300.0, 300.0))

    # Elimination drops (granters are global; Verse grants to the killer)
    A["WeaponDropGranters"] = [placer.place("item_granter", "DR_Drop_WeaponGranter_%d" % (i + 1), P(-4000.0, -1500.0 + i * 300.0)) for i in range(3)]
    A["AmmoDropGranters"] = [placer.place("item_granter", "DR_Drop_AmmoGranter_%d" % (i + 1), P(-4300.0, -1500.0 + i * 300.0)) for i in range(3)]
    A["ConsumableDropGranters"] = [placer.place("item_granter", "DR_Drop_ConsumableGranter_%d" % (i + 1), P(-4600.0, -1500.0 + i * 300.0)) for i in range(3)]
    A["MythicDropGranters"] = [placer.place("item_granter", "DR_Drop_MythicGranter_%d_%s" % (i, n), P(-4900.0, -1500.0 + i * 300.0)) for i, n in enumerate(mythics)]
    A["MythicDropSpawners"] = [placer.place("item_spawner", "DR_Drop_MythicSpawner_%d_%s" % (i, n), P(-5200.0, -1500.0 + i * 300.0)) for i, n in enumerate(mythics)]
    A["LootOgreDropGranters"] = [placer.place("item_granter", "DR_Drop_LootOgreGranter_%d" % (i + 1), P(-5500.0, -1500.0 + i * 300.0)) for i in range(2)]

    # Minibosses (Kado Thorne round 2, Caretaker round 3, Endless)
    mx, my = DISTRICTS[1][2], DISTRICTS[1][3]
    A["dr_mini_KadoSpawner"] = placer.place("guard_spawner", "DR_Mini_KadoSpawner", P(mx, my + 1200.0))
    A["dr_mini_EndlessKadoSpawner"] = placer.place("guard_spawner", "DR_Mini_EndlessKadoSpawner", P(mx + 600.0, my + 1200.0))
    cx, cy = DISTRICTS[2][2], DISTRICTS[2][3]
    A["dr_mini_CaretakerSpawner"] = placer.place("npc_spawner", "DR_Mini_CaretakerSpawner", P(cx, cy + 1200.0))
    A["dr_mini_EndlessCaretakerSpawner"] = placer.place("npc_spawner", "DR_Mini_EndlessCaretakerSpawner", P(cx + 600.0, cy + 1200.0))
    A["dr_mini_KadoLoot"] = [placer.place("item_spawner", "DR_Mini_KadoLoot", P(mx, my + 800.0))]
    A["dr_mini_CaretakerLoot"] = [placer.place("item_spawner", "DR_Mini_CaretakerLoot", P(cx, cy + 800.0))]
    trig = ["Round2StartTrigger", "Round3StartTrigger", "KadoSpawnTrigger", "CaretakerSpawnTrigger", "EndlessWaveTrigger",
            "EndEncounterTrigger", "ResetRunTrigger", "CaretakerSafeCenter", "EndlessSafeCenter"]
    for i, t in enumerate(trig):
        x = mx if "Caretaker" not in t and "Endless" not in t else cx
        A["dr_mini_" + t] = placer.place("trigger", "DR_Mini_%s" % t, P(x - 1500.0 + i * 300.0, my - 4200.0 if x == mx else cy - 4200.0))
    A["dr_mini_AnnounceHUD"] = placer.place("hud_message", "DR_Mini_AnnounceHUD", P(-1800.0, 1200.0))
    A["dr_mini_WarningHUD"] = placer.place("hud_message", "DR_Mini_WarningHUD", P(-1800.0, 1500.0))
    for i, t in enumerate(["MinigunAudio", "WarningAudio", "LaserAudio", "SlamAudio", "LootAudio"]):
        A["dr_mini_" + t] = placer.place("audio_player", "DR_Mini_%s" % t, P(-5800.0, -1500.0 + i * 300.0))
    A["dr_mini_MinigunVFX"] = [placer.place("vfx_spawner", "DR_Mini_MinigunVFX", P(mx + 300.0, my, 200.0))]
    A["dr_mini_SlamVFX"] = [placer.place("vfx_spawner", "DR_Mini_SlamVFX", P(cx + 300.0, cy, 200.0))]
    A["dr_mini_LootVFX"] = [placer.place("vfx_spawner", "DR_Mini_LootVFX", P(mx, my + 800.0, 150.0))]
    A["dr_mini_KnockbackDevices"] = [placer.place("movement_modulator", "DR_Mini_Knockback", P(mx - 600.0, my, 100.0))]
    A["dr_mini_EndlessKnockbackDevices"] = [placer.place("movement_modulator", "DR_Mini_EndlessKnockback", P(cx - 600.0, cy, 100.0))]
    return A


VERSE_DEVICES = [
    "demon_rush_wave_manager", "honmoon_storm_director", "stackable_perk_engine", "demon_rush_vending_and_allies",
    "dr_vend_controller", "dr_tiger_controller", "dr_rank_progression", "dr_mini_controller",
]

WAVE_PROPS = ["StartRunButton", "LobbyTeleporter", "ArenaTeleporters", "PlayerSpawners", "PlayerEliminations",
              "BasicDemonSpawners", "SmallDemonSpawners", "ShieldDemonSpawners", "PoisonDemonSpawners",
              "RangedDemonSpawners", "IceDemonSpawners", "OgreSpawners", "ExplodingOgreSpawners", "PoisonOgreSpawners",
              "MegaOgreSpawners", "MegaLootOgreSpawners", "DemonManagers", "AnnounceHUD", "StatusHUD", "ResultsHUD",
              "ScoreBoard", "BestScoreBillboard", "BestWaveBillboard", "LongestSurvivalBillboard", "VictoryAccolade",
              "WaveAudio", "WeaponDropGranters", "AmmoDropGranters", "ConsumableDropGranters", "DropItemSpawners",
              "MythicDropGranters", "MythicDropSpawners", "LootOgreDropGranters", "HonmoonHealButtons",
              "HonmoonShieldButtons", "StationHUD"]
WAVE_REFS = {"StormDirector": "honmoon_storm_director", "PerkEngine": "stackable_perk_engine",
             "VendingAllies": "demon_rush_vending_and_allies", "VendBench": "dr_vend_controller",
             "TigerStatue": "dr_tiger_controller", "RankProgression": "dr_rank_progression",
             "Minibosses": "dr_mini_controller"}
PROPS = {
    "honmoon_storm_director": ["HoldStorms", "SlowMoveStorms", "ShrinkStorms", "ExpandStorms", "IntermissionStorm",
                               "StormHUD", "StormAudio", "StormShiftVFX"],
    "stackable_perk_engine": ["PerkChoiceButtons", "RerollButton", "DropPerkButton", "ClaimDroppedPerkButton",
                              "ShowBuildButton", "DraftHUD", "PerkHUD", "SynergyHUD", "PerkAudio", "SynergyVFX",
                              "MovementTierSettings", "SpeedModulator", "DamageAmplifier", "PerkDraftPopups",
                              "PerkShrineButtons", "PerkShrineTriggers"],
    "demon_rush_vending_and_allies": ["MythicGranters", "MythicBuyButtons", "DisplayVendingMachines", "SupplyGranters",
                                      "SupplyBuyButtons", "AllySpawners", "AllyHireButtons", "ShopHUD", "ShopBillboard",
                                      "PurchaseAudio", "AllyHiredVFX"],
    "dr_vend_controller": ["dr_vend_granters", "dr_vend_removers", "dr_vend_detectors", "dr_vend_ammo",
                           "dr_vend_machines", "dr_vend_buttons", "dr_vend_upgrade_buttons", "dr_vend_inspect_buttons",
                           "dr_vend_billboards", "dr_vend_item_granters", "dr_vend_mythic_detectors",
                           "dr_vend_cleanup_removers", "dr_vend_hud"],
    "dr_tiger_controller": ["dr_tiger_statue", "dr_tiger_tier_buttons", "dr_tiger_confirm", "dr_tiger_cancel",
                            "dr_tiger_reset", "dr_tiger_hud", "dr_tiger_billboard", "dr_tiger_locked_vfx",
                            "dr_tiger_ready_vfx", "dr_tiger_tier_vfx", "dr_tiger_vote_vfx", "dr_tiger_confirm_vfx",
                            "dr_tiger_tier_audio"],
    "dr_rank_progression": ["dr_rank_ProgressHUD", "dr_rank_CombatHUD", "dr_rank_SupportHUD", "dr_rank_LevelUpHUD",
                            "dr_rank_NoticeHUD", "dr_rank_RankTrackers", "dr_rank_XPTrackers", "dr_rank_LobbyBillboards",
                            "dr_rank_DetailsButtons", "dr_rank_StartingAmmoGranters", "dr_rank_StartingShardGranters",
                            "dr_rank_AmmoDripGranters"],
    "dr_mini_controller": ["dr_mini_Round2StartTrigger", "dr_mini_Round3StartTrigger", "dr_mini_KadoSpawnTrigger",
                           "dr_mini_CaretakerSpawnTrigger", "dr_mini_EndlessWaveTrigger", "dr_mini_EndEncounterTrigger",
                           "dr_mini_ResetRunTrigger", "dr_mini_KadoSpawner", "dr_mini_CaretakerSpawner",
                           "dr_mini_EndlessKadoSpawner", "dr_mini_EndlessCaretakerSpawner", "dr_mini_KadoLoot",
                           "dr_mini_CaretakerLoot", "dr_mini_AnnounceHUD", "dr_mini_WarningHUD", "dr_mini_MinigunAudio",
                           "dr_mini_WarningAudio", "dr_mini_LaserAudio", "dr_mini_SlamAudio", "dr_mini_LootAudio",
                           "dr_mini_MinigunVFX", "dr_mini_SlamVFX", "dr_mini_LootVFX", "dr_mini_KnockbackDevices",
                           "dr_mini_EndlessKnockbackDevices", "dr_mini_CaretakerSafeCenter", "dr_mini_EndlessSafeCenter"],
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


def wire_all(placer, A):
    w = Wirer(placer)
    V = {}
    verse_classes, verse_debug = discover_verse_classes(VERSE_DEVICES, ("DemonRush", "DemonRushEndless", "KPDH"))
    w.verse_debug = verse_debug
    z = placer.floor_z
    for idx, name in enumerate(VERSE_DEVICES):
        a = placer.find_verse_device([name], [name, "DR_Verse_" + name])
        if a is None and name in verse_classes:
            try:
                loc = unreal.Vector(-1800.0 + idx * 140.0, -1800.0, z)
                a = placer.sub.spawn_actor_from_class(verse_classes[name], loc)
                if a is not None:
                    label = "DR_Verse_" + name
                    a.set_actor_label(label)
                    try:
                        a.set_folder_path(PREFIX + "/Verse")
                    except Exception:
                        pass
                    placer.by_label[label] = a
                    placer.actors.append(a)
                    placer.placed.append((label, "verse:" + name, (loc.x, loc.y, loc.z)))
                    log("VERSE_DEVICE_SPAWNED|%s|%s" % (name, describe(a)))
            except Exception as _se:
                log("VERSE_SPAWN_ERROR|%s|%s" % (name, _se))
        V[name] = a
        log(("VERSE_DEVICE_FOUND|%s|%s|%s" % (name, describe(a), a.get_class().get_path_name())) if a is not None
            else "VERSE_DEVICE_MISSING|%s|compile Verse, then rerun to auto-spawn and wire" % name)
        if a is None:
            w.missing_devices.append(name)
    M = "demon_rush_wave_manager"
    for prop in WAVE_PROPS:
        w.wire(V[M], M, prop, A.get(prop))
    for prop, target in WAVE_REFS.items():
        w.wire(V[M], M, prop, V[target])
    for dev, props in PROPS.items():
        for prop in props:
            w.wire(V[dev], dev, prop, A.get(prop))
    w.wire(V["dr_vend_controller"], "dr_vend_controller", "dr_vend_perk_engine", V["stackable_perk_engine"])
    all_demons = []
    for k in ["BasicDemonSpawners", "SmallDemonSpawners", "ShieldDemonSpawners", "PoisonDemonSpawners", "RangedDemonSpawners",
              "IceDemonSpawners", "OgreSpawners", "ExplodingOgreSpawners", "PoisonOgreSpawners", "MegaOgreSpawners",
              "MegaLootOgreSpawners"]:
        all_demons.extend([a for a in A.get(k, []) if a is not None])
    w.wire(V["dr_tiger_controller"], "dr_tiger_controller", "dr_tiger_enemy_spawners", all_demons, "all demon spawners")
    w.wire(V["dr_tiger_controller"], "dr_tiger_controller", "dr_tiger_managers", A.get("DemonManagers"))
    if V["dr_mini_controller"] is not None:
        w.wire(V["dr_mini_controller"], "dr_mini_controller", "dr_mini_ScoreManager", A.get("ScoreBoard"))
    return w, V


SETTINGS_NOTES = [
    "Every Demon Spawner: Enabled At Game Start = Off. MegaOgreSpawners[0] is the Final Boss.",
    "Storm controllers: Storm Visuals = Honmoon Storm, Generate Storm On Game Start = No; assign beacons per phase.",
    "PerkDraftPopups: Button Count = 5.",
    "Ally spawners: Can Be Hired = On, spawn at game start off.",
    "Elimination Manager: Target = Players.",
    "stackable_perk_engine UseDamageAmplifier = true if damage perks should apply.",
    "Storm beacons are placed for phase authoring; they are not @editable fields.",
    "Optional trigger input/output arrays (rank, tiger, vending lifecycle) are left for manual wiring.",
]


def write_report(placer, w, V, error=None):
    lines = ["DEMON RUSH ENDLESS V2 - FULL ISLAND ASSEMBLY REPORT"]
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
        is_info = "unknown"
        cleaned = []
        with unreal.ScopedEditorTransaction("Assemble Demon Rush Endless"):
            A = build(placer)
            w, V = wire_all(placer, A)
            is_info = deduplicate_island_settings()
            cleaned = cleanup_disallowed_actors()
        save_all_packages()
        try:
            all_a = unreal.EditorLevelLibrary.get_all_level_actors()
            summary = [
                "DR_V2_STATUS_SUMMARY",
                "TOTAL_ACTORS=%d" % len(all_a),
                "PLACED=%d REUSED=%d FAILED=%d" % (len(placer.placed), len(placer.reused), len(placer.failed)),
                "WIRED=%d MANUAL=%d" % (len(w.wired), len(w.manual)),
                "VERSE_FOUND=%d/%d" % (sum(1 for v in V.values() if v is not None), len(VERSE_DEVICES)),
                "VERSE_KEYS=" + ",".join("%s:%s" % (k, "OK" if V.get(k) else "MISSING") for k in VERSE_DEVICES),
                "ISLAND_SETTINGS=" + is_info,
                "CLEANED_DISALLOWED=%d" % len(cleaned),
                "VERSE_DEBUG=" + " | ".join(getattr(w, "verse_debug", [])[:10]),
            ]
            for line in summary:
                log(line)
            with open(r"C:\Users\user\dr_v2_status.txt", "w", encoding="utf-8") as sf:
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
    print("DR_FULL_ASSEMBLY_DONE")


main()
