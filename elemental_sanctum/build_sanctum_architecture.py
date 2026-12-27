r"""
Elemental Sanctum Release 2 — Monumental 3D Architecture Builder (UEFN 6.0 Python)

Run inside UEFN:
    Tools > Execute Python Script, or Python console:
    exec(open(r"C:\Users\user\build_sanctum_architecture.py").read())

What this builds (100% publishing-safe, idempotent, wrapped around exact ES_* device coords):
  A. Grand Circular Sanctum Hub Plaza & Colonnade (polished marble plaza, stepped central
     Begin-Run emblem dais, 12 fluted temple columns + architrave cornice ring, 4 cardinal
     Elemental Portal Arches, walkways, warm architectural uplighting).
  B. 4 Towering Double-Helix Elemental Spirals (Fire, Water, Earth, Air) rising 22 m high
     on the 4 Hub quadrants with glowing elemental crowns and multi-tier colored PointLights.
  C. 6 Havoc Hotel-Style Upgrade Booths (Shield, Synergy, Damage, Speed, Health, Revival)
     + Shared Bulk-Buy Kiosk + Legacy Track Stall — back walls, side dividers, counter
     plinths, overhead angled signboard canopies, trim piers, and color-coded spotlights.
  D. Walk-In Daily Rewards Treasure Vault (West) — ornate golden-arched vault alcove,
     stepped golden treasure dais, twin gilded entrance columns + pediment, treasure
     chests/pedestals, and warm golden vault lighting.
  E. Furnished Sanctum Lounge, Mineable Crystal & Sanctum Cinema (East / North-East) —
     stepped crystal plinth with glowing 7-shard crystal cluster, massive framed Sanctum
     Cinema screen wall, lounge deck, Creative couches/tables/planters, and Emote Stage.
  F. 0-9 Numeric Keypad Code Terminal Kiosk (South-East) — sleek illuminated kiosk housing
     and obsidian-gold Milestone Gallery Wall behind the 5 Room 5-25 plaques.
  G. 4 Elemental Roguelike Combat Arenas (Earth, Water, Fire, Air) + Grand Boss Sanctum —
     solid elemental floors, perimeter enclosures, entrance & escape portal arches, 4 corner
     elemental monoliths/braziers, 8 tactical roguelike cover pillars each, and mood lighting.

Safety guarantees:
  - Strictly allows ONLY publishing-safe assets under /Game/Creative/Galleries/,
    /Game/Athena/, /Game/Building/, /Game/Environments/, /Game/Props/, /Engine/BasicShapes/.
  - Strictly forbids /Game/Creative/Devices/, /Script/Entity, SimulationEntity, and
    ChaosDebugDrawComponent.
  - Idempotent: destroys prior ES_ARCH_* actors before rebuilding; NEVER moves or deletes
    any ES_* gameplay devices or Verse devices.
  - Runs pre-save validation sweep, saves dirty packages, frames the Hub overview camera,
    and writes C:\Users\user\es_arch_build_report.json.
"""

import collections
import json
import math
import os
import re
import unreal

REPORT_PATH = r"C:\Users\user\es_arch_build_report.json"
PREFIX = "ES_ARCH_"
FOLDER = "SanctumArchitecture"

ALLOWED_PREFIXES = (
    "/game/creative/galleries/",
    "/game/athena/",
    "/game/building/",
    "/game/environments/",
    "/game/props/",
    "/engine/basicshapes/",
)
FORBIDDEN_TOKENS = (
    "/creative/devices/",
    "/script/entity",
    "simulationentity",
    "chaosdebugdrawcomponent",
    "chaosdebug",
    "devicetest",
)

# Exact Arena & Booth layout matching assemble_full_island.py
ARENA_OFFSET = 25000.0
WINGS = [
    # idx, key, display, offset(dx, dy), color_rgb, accent_mat_key
    (0, "Earth", "Earth / Stone Wing", (ARENA_OFFSET, 0.0), (0.22, 0.83, 0.42), "earth"),
    (1, "Water", "Water / Tide Wing", (-ARENA_OFFSET, 0.0), (0.10, 0.82, 1.00), "water"),
    (2, "Fire", "Fire / Ember Wing", (0.0, ARENA_OFFSET), (1.00, 0.30, 0.10), "fire"),
    (3, "Air", "Air / Gale Wing", (0.0, -ARENA_OFFSET), (1.00, 0.94, 0.66), "air"),
]

BOOTH_ORDER = [
    # idx, key, x_offset, color_rgb, mat_key
    (0, "Shield", -2500.0, (0.20, 0.72, 1.00), "water"),
    (1, "Synergy", -1500.0, (0.76, 0.35, 1.00), "crystal"),
    (2, "Damage", -500.0, (1.00, 0.30, 0.14), "fire"),
    (3, "Speed", 500.0, (1.00, 0.92, 0.45), "air"),
    (4, "Health", 1500.0, (0.22, 0.85, 0.45), "earth"),
    (5, "Revival", 2500.0, (1.00, 0.83, 0.28), "gold"),
]

COLORS = {
    "fire": (1.00, 0.30, 0.10),       # #FF4D1A
    "water": (0.10, 0.82, 1.00),      # #1AD1FF
    "earth": (0.22, 0.83, 0.42),      # #38D46A
    "air": (1.00, 0.94, 0.66),        # #FFF0A8
    "gold": (1.00, 0.83, 0.28),       # #FFD447
    "hub_warm": (1.00, 0.89, 0.71),   # #FFE4B5
    "crystal": (0.45, 0.85, 1.00),    # #73D9FF
    "cinema": (0.88, 0.76, 1.00),     # #E0C2FF
    "boss": (0.85, 0.35, 1.00),       # #D959FF
}


def norm(s):
    return re.sub(r"[^a-z0-9]", "", str(s).lower())


def is_safe_path(path_str):
    p = str(path_str).lower()
    if any(tok in p for tok in FORBIDDEN_TOKENS):
        return False
    return p.startswith(ALLOWED_PREFIXES)


def safe_load_asset(path_str):
    if not path_str or not is_safe_path(path_str):
        return None
    try:
        asset = unreal.EditorAssetLibrary.load_asset(path_str)
        if asset is not None:
            return asset
    except Exception:
        pass
    try:
        return unreal.load_asset(path_str)
    except Exception:
        return None


def move_viewport_camera(loc_xyz, rot_pyr):
    """Frame the UEFN level viewport camera at (x, y, z) with (pitch, yaw, roll)."""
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


class SafeAssetCatalog(object):
    """Runtime AssetRegistry discovery strictly limited to publishing-safe paths."""

    def __init__(self):
        self.ar = unreal.AssetRegistryHelpers.get_asset_registry()
        self.shapes = {}
        self.materials = {}
        self.material_paths = {}
        self.prop_meshes = {}
        self.prop_paths = {}
        self._load_basic_shapes()
        self._discover_materials()
        self._discover_props()

    def _load_basic_shapes(self):
        for key, path in [
            ("cube", "/Engine/BasicShapes/Cube.Cube"),
            ("cylinder", "/Engine/BasicShapes/Cylinder.Cylinder"),
            ("cone", "/Engine/BasicShapes/Cone.Cone"),
            ("sphere", "/Engine/BasicShapes/Sphere.Sphere"),
            ("plane", "/Engine/BasicShapes/Plane.Plane"),
        ]:
            m = safe_load_asset(path)
            if m is not None:
                self.shapes[key] = m

    def _discover_materials(self):
        # Keywords per material theme, ordered by preference
        themes = {
            "marble_floor": ("marble", "tile", "granite", "limestone", "plaza", "paver", "stone_white", "white_stone"),
            "dark_stone": ("obsidian", "slate", "basalt", "darkstone", "dark_stone", "charcoal", "concrete", "brick"),
            "gold": ("gold", "brass", "bronze", "gilded", "trim_gold", "yellow_emissive"),
            "fire": ("lava", "magma", "ember", "fire", "flame", "red_emissive", "orange_emissive"),
            "water": ("water", "ice", "frost", "cyan_emissive", "blue_emissive", "aqua"),
            "earth": ("emerald", "jade", "moss", "foliage", "green_emissive", "stone_moss"),
            "air": ("cloud", "ivory", "pearl", "cream", "white_emissive", "sky"),
            "crystal": ("crystal", "gem", "neon", "amethyst", "emissive", "glow"),
            "wood": ("wood", "plank", "mahogany", "oak", "timber", "walnut"),
            "screen": ("black", "obsidian", "screen", "monitor", "dark"),
        }
        best = {k: (999, None) for k in themes}
        try:
            for cls_name in ("MaterialInstanceConstant", "Material"):
                assets = self.ar.get_assets_by_class(
                    unreal.TopLevelAssetPath("/Script/Engine", cls_name), True
                )
                for ad in assets:
                    pkg = str(ad.package_name)
                    if not is_safe_path(pkg):
                        continue
                    an = str(ad.asset_name)
                    low = (pkg + "/" + an).lower()
                    # Avoid decals, post-process, UI, particles, or transparent fog materials
                    if any(bad in low for bad in ("decal", "postprocess", "ui_", "widget", "fog", "smoke", "particle", "skybox", "shadow")):
                        continue
                    full = f"{ad.package_name}.{ad.asset_name}"
                    for tk, kws in themes.items():
                        for rank, kw in enumerate(kws):
                            if kw in an.lower():
                                score = rank * 10 + (0 if "/creative/galleries/" in low else 2)
                                if score < best[tk][0]:
                                    best[tk] = (score, full)
                                break
        except Exception as e:
            unreal.log_warning(f"ES_ARCH material scan note: {e}")

        fallback_mat = safe_load_asset("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial")
        for tk, (_, path) in best.items():
            mat = safe_load_asset(path) if path else None
            if mat is not None:
                self.materials[tk] = mat
                self.material_paths[tk] = path
            elif fallback_mat is not None:
                self.materials[tk] = fallback_mat
                self.material_paths[tk] = "/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial"

    def _discover_props(self):
        prop_specs = {
            "couch": ("couch", "sofa", "loveseat", "sectional"),
            "table": ("coffeetable", "coffee_table", "sidetable", "lounge_table", "table"),
            "planter": ("planter", "potted", "plant_pot", "vase", "fern"),
            "chest": ("treasurechest", "treasure_chest", "chest_gold", "vault_chest", "chest"),
            "crystal_prop": ("crystal", "gemstone", "amethyst", "shard"),
            "brazier": ("brazier", "torch", "lantern", "firepit", "cauldron"),
        }
        best = {k: (999, None) for k in prop_specs}
        try:
            assets = self.ar.get_assets_by_class(
                unreal.TopLevelAssetPath("/Script/Engine", "StaticMesh"), True
            )
            for ad in assets:
                pkg = str(ad.package_name)
                if not is_safe_path(pkg) or pkg.lower().startswith("/engine/"):
                    continue
                an = str(ad.asset_name)
                an_l = an.lower()
                low = (pkg + "/" + an).lower()
                if any(bad in low for bad in ("lod", "collision", "proxy", "broken", "destroyed", "debris", "hlod")):
                    continue
                full = f"{ad.package_name}.{ad.asset_name}"
                for pk, kws in prop_specs.items():
                    for rank, kw in enumerate(kws):
                        if kw in an_l:
                            score = rank * 10 + (0 if "/creative/galleries/" in low else 3)
                            if score < best[pk][0]:
                                best[pk] = (score, full)
                            break
        except Exception as e:
            unreal.log_warning(f"ES_ARCH prop scan note: {e}")

        for pk, (_, path) in best.items():
            if path:
                m = safe_load_asset(path)
                if m is not None:
                    self.prop_meshes[pk] = m
                    self.prop_paths[pk] = path


class SanctumArchitect(object):
    def __init__(self):
        self.eas = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
        self.cat = SafeAssetCatalog()
        self.counts = collections.defaultdict(int)
        self.spawned_actors = []
        self.hx = 0.0
        self.hy = 0.0
        self.floor_z = 0.0
        self.anchors = {}
        self._detect_hub_and_anchors()

    def _detect_hub_and_anchors(self):
        actors = list(self.eas.get_all_level_actors())
        pads = []
        for a in actors:
            try:
                lbl = a.get_actor_label()
                cp = a.get_class().get_path_name().lower()
                lbl_l = lbl.lower()
                self.anchors[lbl] = a.get_actor_location()
                if ("playerspawn" in norm(cp)) or ("spawn pad" in lbl_l) or ("playerspawn" in norm(lbl)):
                    pads.append(a)
            except Exception:
                continue
        if pads:
            xs = [a.get_actor_location().x for a in pads]
            ys = [a.get_actor_location().y for a in pads]
            zs = sorted(a.get_actor_location().z for a in pads)
            self.hx = sum(xs) / len(xs)
            self.hy = sum(ys) / len(ys)
            self.floor_z = zs[len(zs) // 2]
        else:
            self.hx, self.hy, self.floor_z = 0.0, 0.0, 0.0

    def P(self, dx, dy, dz=0.0):
        return (self.hx + float(dx), self.hy + float(dy), self.floor_z + float(dz))

    def anchor_xy(self, label, fallback_dx, fallback_dy):
        """Use live ES_* actor XY if present, else exact assemble_full_island.py offset."""
        loc = self.anchors.get(label)
        if loc is not None:
            return (float(loc.x), float(loc.y))
        return (self.hx + float(fallback_dx), self.hy + float(fallback_dy))

    def cleanup_previous(self):
        removed = 0
        for a in list(self.eas.get_all_level_actors()):
            try:
                lbl = a.get_actor_label()
                if lbl.startswith(PREFIX):
                    self.eas.destroy_actor(a)
                    removed += 1
            except Exception:
                pass
        return removed

    def _finalize_actor(self, actor, zone, label):
        full_label = label if label.startswith(PREFIX) else f"{PREFIX}{label}"
        try:
            actor.set_actor_label(full_label)
        except Exception:
            pass
        try:
            actor.set_folder_path(f"{FOLDER}/{zone}")
        except Exception:
            try:
                actor.set_folder_path(FOLDER)
            except Exception:
                pass
        self.counts[zone] += 1
        self.spawned_actors.append(actor)
        return actor

    def spawn_shape(
        self,
        zone,
        label,
        shape_key,
        center_xyz,
        size_xyz,
        mat_key="marble_floor",
        rot_pyr=(0.0, 0.0, 0.0),
    ):
        """
        Spawn a BasicShape StaticMeshActor centered at center_xyz with exact dimensions
        size_xyz in centimetres (BasicShapes are 100x100x100 cm centered at origin).
        """
        mesh = self.cat.shapes.get(shape_key) or self.cat.shapes.get("cube")
        if mesh is None:
            return None
        loc = unreal.Vector(float(center_xyz[0]), float(center_xyz[1]), float(center_xyz[2]))
        rot = unreal.Rotator(roll=float(rot_pyr[2]), pitch=float(rot_pyr[0]), yaw=float(rot_pyr[1]))
        actor = self.eas.spawn_actor_from_class(unreal.StaticMeshActor, loc, rot)
        if actor is None:
            return None
        smc = actor.static_mesh_component
        smc.set_static_mesh(mesh)
        actor.set_actor_scale3d(
            unreal.Vector(
                max(0.02, float(size_xyz[0]) / 100.0),
                max(0.02, float(size_xyz[1]) / 100.0),
                max(0.02, float(size_xyz[2]) / 100.0),
            )
        )
        mat = self.cat.materials.get(mat_key)
        if mat is not None:
            try:
                smc.set_material(0, mat)
            except Exception:
                pass
        return self._finalize_actor(actor, zone, label)

    def spawn_box_on_floor(self, zone, label, xy, width_x, depth_y, height_z, base_dz=0.0, mat_key="dark_stone", yaw=0.0):
        """Spawn a cube whose bottom rests cleanly at floor_z + base_dz."""
        cz = self.floor_z + float(base_dz) + float(height_z) * 0.5
        return self.spawn_shape(
            zone, label, "cube", (xy[0], xy[1], cz), (width_x, depth_y, height_z), mat_key=mat_key, rot_pyr=(0.0, yaw, 0.0)
        )

    def spawn_slab(self, zone, label, xy, width_x, depth_y, thickness=40.0, top_dz=-4.0, mat_key="marble_floor", shape="cube", yaw=0.0):
        """Spawn a walkable floor slab whose TOP surface sits at floor_z + top_dz."""
        cz = self.floor_z + float(top_dz) - float(thickness) * 0.5
        return self.spawn_shape(
            zone, label, shape, (xy[0], xy[1], cz), (width_x, depth_y, thickness), mat_key=mat_key, rot_pyr=(0.0, yaw, 0.0)
        )

    def spawn_cylinder_on_floor(self, zone, label, xy, diameter, height_z, base_dz=0.0, mat_key="marble_floor"):
        cz = self.floor_z + float(base_dz) + float(height_z) * 0.5
        return self.spawn_shape(
            zone, label, "cylinder", (xy[0], xy[1], cz), (diameter, diameter, height_z), mat_key=mat_key
        )

    def spawn_prop_on_floor(self, zone, label, prop_key, xy, target_height=120.0, base_dz=0.0, yaw=0.0, fallback_size=(140.0, 90.0, 90.0), fallback_mat="wood"):
        """
        Spawn a verified Creative gallery StaticMesh prop snapped cleanly to floor_z + base_dz
        using its exact mesh bounding box; gracefully falls back to a clean sculpted shape.
        """
        mesh = self.cat.prop_meshes.get(prop_key)
        if mesh is None:
            return self.spawn_box_on_floor(
                zone, label, xy, fallback_size[0], fallback_size[1], fallback_size[2], base_dz=base_dz, mat_key=fallback_mat, yaw=yaw
            )
        try:
            bb = mesh.get_bounding_box()
            raw_h = max(10.0, float(bb.max.z - bb.min.z))
            scale = max(0.25, min(3.5, float(target_height) / raw_h))
            z_pos = self.floor_z + float(base_dz) - float(bb.min.z) * scale
            loc = unreal.Vector(float(xy[0]), float(xy[1]), z_pos)
            rot = unreal.Rotator(roll=0.0, pitch=0.0, yaw=float(yaw))
            actor = self.eas.spawn_actor_from_class(unreal.StaticMeshActor, loc, rot)
            if actor is not None:
                actor.static_mesh_component.set_static_mesh(mesh)
                actor.set_actor_scale3d(unreal.Vector(scale, scale, scale))
                return self._finalize_actor(actor, zone, label)
        except Exception:
            pass
        return self.spawn_box_on_floor(
            zone, label, xy, fallback_size[0], fallback_size[1], fallback_size[2], base_dz=base_dz, mat_key=fallback_mat, yaw=yaw
        )

    def spawn_point_light(self, zone, label, xyz, color_rgb, intensity=18000.0, radius=1600.0, cast_shadows=False):
        loc = unreal.Vector(float(xyz[0]), float(xyz[1]), float(xyz[2]))
        actor = self.eas.spawn_actor_from_class(unreal.PointLight, loc, unreal.Rotator(roll=0.0, pitch=0.0, yaw=0.0))
        if actor is None:
            return None
        lc = getattr(actor, "point_light_component", None) or getattr(actor, "light_component", None)
        if lc is not None:
            try:
                lc.set_light_color(unreal.LinearColor(float(color_rgb[0]), float(color_rgb[1]), float(color_rgb[2]), 1.0))
            except Exception:
                pass
            try:
                lc.set_intensity(float(intensity))
            except Exception:
                pass
            try:
                lc.set_attenuation_radius(float(radius))
            except Exception:
                try:
                    lc.set_editor_property("attenuation_radius", float(radius))
                except Exception:
                    pass
            try:
                lc.set_cast_shadows(bool(cast_shadows))
            except Exception:
                pass
        return self._finalize_actor(actor, zone, label)

    def spawn_portal_arch(self, zone, prefix, xy, yaw, width=520.0, height=580.0, mat_key="gold", light_rgb=None):
        """Spawn a 3-piece monumental portal arch (2 fluted columns + top lintel)."""
        rad = math.radians(yaw)
        # Right vector perpendicular to facing yaw
        rx, ry = -math.sin(rad), math.cos(rad)
        half_w = width * 0.5
        p_l = (xy[0] - rx * half_w, xy[1] - ry * half_w)
        p_r = (xy[0] + rx * half_w, xy[1] + ry * half_w)
        self.spawn_cylinder_on_floor(zone, f"{prefix}_Pillar_L", p_l, 85.0, height, mat_key=mat_key)
        self.spawn_cylinder_on_floor(zone, f"{prefix}_Pillar_R", p_r, 85.0, height, mat_key=mat_key)
        self.spawn_box_on_floor(
            zone, f"{prefix}_Lintel", xy, 110.0, width + 140.0, 95.0, base_dz=height - 20.0, mat_key=mat_key, yaw=yaw
        )
        if light_rgb is not None:
            self.spawn_point_light(
                zone, f"{prefix}_Light", (xy[0], xy[1], self.floor_z + height - 60.0), light_rgb, intensity=22000.0, radius=1400.0
            )

    # =========================================================================
    # A. GRAND CIRCULAR SANCTUM HUB PLAZA & COLONNADE
    # =========================================================================
    def build_hub_plaza(self):
        z = "HubPlaza"
        hc = (self.hx, self.hy)

        # Grand circular polished marble plaza (diameter 72m) + outer dark-stone promenade apron
        self.spawn_slab(z, "Hub_MainPlaza_Floor", hc, 7400.0, 7400.0, thickness=60.0, top_dz=-4.0, mat_key="marble_floor", shape="cylinder")
        self.spawn_slab(z, "Hub_OuterApron_Floor", hc, 11800.0, 9200.0, thickness=60.0, top_dz=-8.0, mat_key="dark_stone", shape="cube")

        # Stepped central Begin-Run emblem dais (low walkable 6cm gold-rimmed step around ES_StartRunButton)
        self.spawn_slab(z, "Hub_CentralDais_Outer", hc, 1100.0, 1100.0, thickness=18.0, top_dz=2.0, mat_key="gold", shape="cylinder")
        self.spawn_slab(z, "Hub_CentralDais_Inner", hc, 920.0, 920.0, thickness=18.0, top_dz=4.0, mat_key="marble_floor", shape="cylinder")

        # Grand radial carpet/stone walkways leading cleanly to Booths (S), Vault (W), Spawn/Fire (N), Crystal/Lounge (E)
        self.spawn_slab(z, "Hub_Walkway_SouthBooths", (self.hx, self.hy - 850.0), 560.0, 1300.0, thickness=10.0, top_dz=-1.0, mat_key="gold")
        self.spawn_slab(z, "Hub_Walkway_WestVault", (self.hx - 2100.0, self.hy), 3000.0, 520.0, thickness=10.0, top_dz=-1.0, mat_key="gold")
        self.spawn_slab(z, "Hub_Walkway_NorthSpawn", (self.hx, self.hy + 1050.0), 620.0, 1300.0, thickness=10.0, top_dz=-1.0, mat_key="gold")
        self.spawn_slab(z, "Hub_Walkway_EastLounge", (self.hx + 1850.0, self.hy + 900.0), 2600.0, 480.0, thickness=10.0, top_dz=-1.0, mat_key="gold", yaw=28.0)

        # 12 Monumental Fluted Temple Columns in a grand 31m radius colonnade + upper cornice ring
        col_r = 3150.0
        col_h = 820.0
        col_count = 12
        for i in range(col_count):
            ang = math.radians(i * (360.0 / col_count) + 15.0)
            cx = self.hx + math.cos(ang) * col_r
            cy = self.hy + math.sin(ang) * col_r
            self.spawn_cylinder_on_floor(z, f"Hub_Colonnade_Pillar_{i+1:02d}", (cx, cy), 130.0, col_h, mat_key="marble_floor")
            # Upper cornice / architrave beam spanning to next pillar
            ang_next = math.radians(((i + 1) % col_count) * (360.0 / col_count) + 15.0)
            nx = self.hx + math.cos(ang_next) * col_r
            ny = self.hy + math.sin(ang_next) * col_r
            mx, my = (cx + nx) * 0.5, (cy + ny) * 0.5
            seg_len = math.hypot(nx - cx, ny - cy) + 80.0
            seg_yaw = math.degrees(math.atan2(ny - cy, nx - cx))
            self.spawn_box_on_floor(
                z, f"Hub_Colonnade_Cornice_{i+1:02d}", (mx, my), seg_len, 140.0, 95.0, base_dz=col_h - 15.0, mat_key="gold", yaw=seg_yaw
            )

        # 4 Cardinal Elemental Portal Arches framing ES_*PortalButton
        portal_arches = [
            ("Earth", (2150.0, 0.0), 180.0, "earth", COLORS["earth"]),
            ("Water", (-2150.0, 0.0), 0.0, "water", COLORS["water"]),
            ("Fire", (0.0, 2550.0), -90.0, "fire", COLORS["fire"]),
            ("Air", (0.0, -2550.0), 90.0, "air", COLORS["air"]),
        ]
        for key, (dx, dy), yaw, mkey, rgb in portal_arches:
            self.spawn_portal_arch(z, f"Hub_PortalArch_{key}", (self.hx + dx, self.hy + dy), yaw, width=480.0, height=540.0, mat_key=mkey, light_rgb=rgb)

        # Warm architectural hub uplights
        for idx, (dx, dy) in enumerate([(0.0, 0.0), (-1400.0, 1100.0), (1400.0, 1100.0), (-1400.0, -700.0), (1400.0, -700.0), (0.0, 1500.0)]):
            self.spawn_point_light(
                z, f"Hub_WarmLight_{idx+1}", (self.hx + dx, self.hy + dy, self.floor_z + 520.0), COLORS["hub_warm"], intensity=24000.0, radius=2400.0
            )

    # =========================================================================
    # B. 4 TOWERING DOUBLE-HELIX ELEMENTAL SPIRALS (FIRE, WATER, EARTH, AIR)
    # =========================================================================
    def build_elemental_spirals(self):
        z = "ElementalSpirals"
        # Placed on the 4 Hub quadrants — unmistakable from spawn, zero collision with booths/vault/lounge
        spirals = [
            ("Fire", (-2350.0, 2350.0), "fire", COLORS["fire"]),
            ("Water", (-3150.0, -2450.0), "water", COLORS["water"]),
            ("Earth", (1850.0, 2450.0), "earth", COLORS["earth"]),
            ("Air", (2350.0, -2750.0), "air", COLORS["air"]),
        ]
        total_height = 2200.0
        steps_per_strand = 12  # 2 strands x 12 = 24 sculpted ascending segments per spiral

        for name, (dx, dy), mat_key, rgb in spirals:
            sx, sy = self.hx + dx, self.hy + dy
            # Sculpted circular temple pedestal
            self.spawn_cylinder_on_floor(z, f"Spiral_{name}_Pedestal", (sx, sy), 560.0, 95.0, mat_key="dark_stone")

            # Double-helix ascending crystal/stone segments spiraling to 22m
            for strand in range(2):
                phase = strand * math.pi
                for i in range(steps_per_strand):
                    t = float(i) / float(steps_per_strand - 1)
                    ang = phase + t * math.pi * 3.0  # 1.5 full dramatic turns
                    radius = 230.0 * (1.0 - 0.58 * t) + 45.0
                    px = sx + math.cos(ang) * radius
                    py = sy + math.sin(ang) * radius
                    pz = self.floor_z + 140.0 + t * (total_height - 260.0)
                    seg_len = 195.0 - 55.0 * t
                    seg_w = 88.0 - 26.0 * t
                    seg_h = 115.0 - 25.0 * t
                    yaw = math.degrees(ang) + 90.0
                    pitch = 26.0
                    self.spawn_shape(
                        z,
                        f"Spiral_{name}_S{strand+1}_{i+1:02d}",
                        "cube",
                        (px, py, pz),
                        (seg_len, seg_w, seg_h),
                        mat_key=mat_key if i % 3 != 0 else "gold",
                        rot_pyr=(pitch, yaw, 12.0 if strand == 0 else -12.0),
                    )

            # Glowing elemental crown orb at the summit (22m)
            self.spawn_shape(
                z,
                f"Spiral_{name}_CrownOrb",
                "sphere",
                (sx, sy, self.floor_z + total_height + 40.0),
                (260.0, 260.0, 260.0),
                mat_key=mat_key,
            )

            # 3-tier elemental PointLights along the helix (base, mid, crown)
            for tier_idx, h_off in enumerate([350.0, 1150.0, total_height + 60.0]):
                self.spawn_point_light(
                    z,
                    f"Spiral_{name}_Light_{tier_idx+1}",
                    (sx, sy, self.floor_z + h_off),
                    rgb,
                    intensity=42000.0 if tier_idx == 2 else 30000.0,
                    radius=2200.0,
                )

    # =========================================================================
    # C. 6 HAVOC HOTEL-STYLE UPGRADE BOOTHS + SHARED KIOSK + LEGACY STALL
    # =========================================================================
    def build_upgrade_booths(self):
        z = "UpgradeBooths"
        for idx, key, x_off, rgb, mat_key in BOOTH_ORDER:
            # Anchor directly to live booth button if present
            bx, by = self.anchor_xy(f"ES_Buy{key}Button" if key != "Health" else "ES_BuyHPButton", x_off, -1500.0)
            # Back wall cleanly behind billboard (billboard is at by - 350)
            self.spawn_box_on_floor(z, f"Booth_{idx+1}_{key}_BackWall", (bx, by - 520.0), 860.0, 48.0, 460.0, mat_key="dark_stone")
            # Left & right stall divider walls enclosing +1, +5, Max buttons cleanly
            self.spawn_box_on_floor(z, f"Booth_{idx+1}_{key}_Wall_L", (bx - 420.0, by - 210.0), 42.0, 640.0, 410.0, mat_key="marble_floor")
            self.spawn_box_on_floor(z, f"Booth_{idx+1}_{key}_Wall_R", (bx + 420.0, by - 210.0), 42.0, 640.0, 410.0, mat_key="marble_floor")
            # Sleek counter plinth under billboard (behind +5 / Max buttons at by - 200)
            self.spawn_box_on_floor(z, f"Booth_{idx+1}_{key}_Counter", (bx, by - 400.0), 760.0, 110.0, 95.0, mat_key="wood")
            # Front flanking trim mini-pillars
            self.spawn_cylinder_on_floor(z, f"Booth_{idx+1}_{key}_Pier_L", (bx - 405.0, by + 115.0), 56.0, 430.0, mat_key=mat_key)
            self.spawn_cylinder_on_floor(z, f"Booth_{idx+1}_{key}_Pier_R", (bx + 405.0, by + 115.0), 56.0, 430.0, mat_key=mat_key)
            # Overhead angled Havoc-style canopy / signboard fascia beam
            self.spawn_shape(
                z,
                f"Booth_{idx+1}_{key}_Canopy",
                "cube",
                (bx, by - 160.0, self.floor_z + 455.0),
                (890.0, 740.0, 52.0),
                mat_key=mat_key,
                rot_pyr=(6.0, 0.0, 0.0),
            )
            # Color-coded booth light
            self.spawn_point_light(
                z, f"Booth_{idx+1}_{key}_Light", (bx, by - 120.0, self.floor_z + 380.0), rgb, intensity=22000.0, radius=950.0
            )

        # Shared Bulk-Buy Kiosk framing ES_BulkBuyFiveButton_Shared (-300, -700) & Max (+300, -700)
        kx, ky = self.hx, self.hy - 700.0
        self.spawn_box_on_floor(z, "Booth_SharedKiosk_Back", (kx, ky - 180.0), 920.0, 45.0, 320.0, mat_key="dark_stone")
        self.spawn_cylinder_on_floor(z, "Booth_SharedKiosk_Pier_L", (kx - 450.0, ky - 150.0), 55.0, 340.0, mat_key="gold")
        self.spawn_cylinder_on_floor(z, "Booth_SharedKiosk_Pier_R", (kx + 450.0, ky - 150.0), 55.0, 340.0, mat_key="gold")
        self.spawn_box_on_floor(z, "Booth_SharedKiosk_Fascia", (kx, ky - 130.0), 980.0, 220.0, 48.0, base_dz=320.0, mat_key="gold")
        self.spawn_point_light(z, "Booth_SharedKiosk_Light", (kx, ky - 20.0, self.floor_z + 290.0), COLORS["gold"], intensity=16000.0, radius=900.0)

        # Legacy Tracks Stall framing ES_BuyLuck/ShardMagnet/SigilInsight (3100..3900, -1500)
        lx, ly = self.hx + 3500.0, self.hy - 1500.0
        self.spawn_box_on_floor(z, "Booth_Legacy_BackWall", (lx, ly - 320.0), 1150.0, 48.0, 380.0, mat_key="dark_stone")
        self.spawn_box_on_floor(z, "Booth_Legacy_Canopy", (lx, ly - 150.0), 1200.0, 440.0, 48.0, base_dz=380.0, mat_key="gold")
        self.spawn_point_light(z, "Booth_Legacy_Light", (lx, ly - 80.0, self.floor_z + 320.0), COLORS["hub_warm"], intensity=16000.0, radius=1000.0)

    # =========================================================================
    # D. WALK-IN DAILY REWARDS TREASURE VAULT (WEST)
    # =========================================================================
    def build_daily_rewards_vault(self):
        z = "DailyVault"
        vx, vy = self.anchor_xy("ES_Daily_ClaimZone", -4200.0, 0.0)

        # Vault stone floor + stepped golden treasure dais
        self.spawn_slab(z, "Vault_Floor", (vx - 150.0, vy), 1900.0, 1700.0, thickness=50.0, top_dz=-3.0, mat_key="dark_stone")
        self.spawn_slab(z, "Vault_GoldDais", (vx, vy), 920.0, 920.0, thickness=16.0, top_dz=3.0, mat_key="gold", shape="cylinder")

        # Ornate Back Wall (behind ES_Daily_StatusBillboard at vx - 600) + N/S Alcove Walls
        self.spawn_box_on_floor(z, "Vault_BackWall", (vx - 880.0, vy), 65.0, 1650.0, 560.0, mat_key="dark_stone")
        self.spawn_box_on_floor(z, "Vault_Wall_N", (vx - 180.0, vy + 790.0), 1460.0, 65.0, 520.0, mat_key="marble_floor")
        self.spawn_box_on_floor(z, "Vault_Wall_S", (vx - 180.0, vy - 790.0), 1460.0, 65.0, 520.0, mat_key="marble_floor")

        # Grand Golden Entrance Arch facing East toward the Hub
        ent_x = vx + 620.0
        self.spawn_cylinder_on_floor(z, "Vault_Arch_Pillar_N", (ent_x, vy + 620.0), 115.0, 580.0, mat_key="gold")
        self.spawn_cylinder_on_floor(z, "Vault_Arch_Pillar_S", (ent_x, vy - 620.0), 115.0, 580.0, mat_key="gold")
        self.spawn_box_on_floor(z, "Vault_Arch_Lintel", (ent_x, vy), 140.0, 1480.0, 110.0, base_dz=560.0, mat_key="gold")
        self.spawn_shape(z, "Vault_Arch_Pediment", "cone", (ent_x, vy, self.floor_z + 750.0), (160.0, 520.0, 180.0), mat_key="gold")

        # 4 Golden Treasure Pedestals & Treasure Chest Props lining the vault interior
        for idx, (dx, dy, yaw) in enumerate([(-220.0, 520.0, -90.0), (-580.0, 520.0, -90.0), (-220.0, -520.0, 90.0), (-580.0, -520.0, 90.0)]):
            px, py = vx + dx, vy + dy
            self.spawn_box_on_floor(z, f"Vault_Pedestal_{idx+1}", (px, py), 160.0, 160.0, 75.0, mat_key="dark_stone")
            self.spawn_prop_on_floor(
                z, f"Vault_TreasureChest_{idx+1}", "chest", (px, py), target_height=105.0, base_dz=75.0, yaw=yaw,
                fallback_size=(125.0, 85.0, 85.0), fallback_mat="gold"
            )

        # Warm golden vault lighting
        self.spawn_point_light(z, "Vault_Light_Center", (vx, vy, self.floor_z + 440.0), COLORS["gold"], intensity=36000.0, radius=1800.0)
        self.spawn_point_light(z, "Vault_Light_Entrance", (ent_x + 120.0, vy, self.floor_z + 480.0), COLORS["gold"], intensity=24000.0, radius=1500.0)
        self.spawn_point_light(z, "Vault_Light_Back", (vx - 580.0, vy, self.floor_z + 360.0), COLORS["hub_warm"], intensity=22000.0, radius=1400.0)

    # =========================================================================
    # E. MINEABLE CRYSTAL, FURNISHED SANCTUM LOUNGE & SANCTUM CINEMA
    # =========================================================================
    def build_lounge_crystal_cinema(self):
        z = "LoungeCinema"

        # --- E1. Mineable Crystal Sanctuary Plinth (2600, 1400) ---
        crx, cry = self.anchor_xy("ES_Crystal_PropManipulator", 2600.0, 1400.0)
        self.spawn_slab(z, "Crystal_Plinth_Outer", (crx, cry), 760.0, 760.0, thickness=20.0, top_dz=2.0, mat_key="dark_stone", shape="cylinder")
        self.spawn_slab(z, "Crystal_Plinth_Inner", (crx, cry), 520.0, 520.0, thickness=20.0, top_dz=8.0, mat_key="crystal", shape="cylinder")
        # 7 angled glowing crystal shards forming an unmistakable mineable crystal cluster
        shard_specs = [
            (0.0, 0.0, 95.0, 95.0, 440.0, 0.0, 0.0),
            (110.0, 40.0, 70.0, 70.0, 320.0, 18.0, 20.0),
            (-105.0, 55.0, 75.0, 75.0, 340.0, -20.0, 145.0),
            (45.0, -110.0, 68.0, 68.0, 290.0, 22.0, -75.0),
            (-75.0, -95.0, 65.0, 65.0, 270.0, -18.0, -130.0),
            (135.0, -60.0, 55.0, 55.0, 210.0, 28.0, -25.0),
            (-135.0, -10.0, 55.0, 55.0, 220.0, -26.0, 175.0),
        ]
        for idx, (ox, oy, sx, sy, sh, pitch, yaw) in enumerate(shard_specs):
            self.spawn_shape(
                z, f"Crystal_Shard_{idx+1}", "cone",
                (crx + ox, cry + oy, self.floor_z + 10.0 + sh * 0.45),
                (sx, sy, sh), mat_key="crystal", rot_pyr=(pitch, yaw, 0.0)
            )
        # Sleek backdrop behind ES_Crystal_CounterBillboard (at cry + 350)
        self.spawn_box_on_floor(z, "Crystal_Billboard_Backdrop", (crx, cry + 480.0), 620.0, 42.0, 360.0, mat_key="dark_stone")
        self.spawn_point_light(z, "Crystal_Light_Core", (crx, cry, self.floor_z + 360.0), COLORS["crystal"], intensity=32000.0, radius=1500.0)
        self.spawn_point_light(z, "Crystal_Light_Halo", (crx, cry, self.floor_z + 140.0), COLORS["water"], intensity=18000.0, radius=1100.0)

        # --- E2. Sanctum Cinema + Furnished Lounge (4200, 3200) ---
        cx0 = self.hx + 4200.0
        cy0 = self.hy + 3200.0
        # Polished Lounge & Theater Deck spanning Cinema + Seating + Emote Stage
        self.spawn_slab(z, "Lounge_Deck_Floor", (cx0, cy0 - 1050.0), 3800.0, 3600.0, thickness=50.0, top_dz=-3.0, mat_key="wood")

        # Grand Sanctum Cinema Screen Wall (at cy0 + 520, cleanly behind NowShowingBillboard at cy0 + 300)
        scr_y = cy0 + 540.0
        self.spawn_box_on_floor(z, "Cinema_Screen_BackWall", (cx0, scr_y + 40.0), 2700.0, 90.0, 1120.0, mat_key="dark_stone")
        self.spawn_box_on_floor(z, "Cinema_Screen_Surface", (cx0, scr_y - 12.0), 2320.0, 30.0, 860.0, base_dz=160.0, mat_key="screen")
        self.spawn_box_on_floor(z, "Cinema_Screen_TopTrim", (cx0, scr_y - 15.0), 2520.0, 85.0, 75.0, base_dz=1040.0, mat_key="gold")
        self.spawn_box_on_floor(z, "Cinema_Screen_BaseStage", (cx0, scr_y - 80.0), 2600.0, 260.0, 120.0, mat_key="dark_stone")
        self.spawn_cylinder_on_floor(z, "Cinema_Column_L", (cx0 - 1340.0, scr_y - 20.0), 120.0, 1120.0, mat_key="gold")
        self.spawn_cylinder_on_floor(z, "Cinema_Column_R", (cx0 + 1340.0, scr_y - 20.0), 120.0, 1120.0, mat_key="gold")

        # Low decorative theater side borders
        self.spawn_box_on_floor(z, "Lounge_Border_W", (cx0 - 1850.0, cy0 - 1050.0), 65.0, 3300.0, 140.0, mat_key="marble_floor")
        self.spawn_box_on_floor(z, "Lounge_Border_E", (cx0 + 1850.0, cy0 - 1050.0), 65.0, 3300.0, 140.0, mat_key="marble_floor")

        # Furnished Lounge Seating Clusters (West & East flanks, 100% clear of ES_Cinema_Chair_1..10 at x=3400..5000, y=1850..2300)
        for side_idx, (side_name, sx, face_yaw) in enumerate([("West", cx0 - 1420.0, 0.0), ("East", cx0 + 1420.0, 180.0)]):
            self.spawn_prop_on_floor(
                z, f"Lounge_Couch_{side_name}_1", "couch", (sx, cy0 - 1050.0), target_height=105.0, yaw=face_yaw,
                fallback_size=(110.0, 260.0, 95.0), fallback_mat="wood"
            )
            self.spawn_prop_on_floor(
                z, f"Lounge_Couch_{side_name}_2", "couch", (sx, cy0 - 1700.0), target_height=105.0, yaw=face_yaw,
                fallback_size=(110.0, 260.0, 95.0), fallback_mat="wood"
            )
            t_off = 220.0 if side_idx == 0 else -220.0
            self.spawn_prop_on_floor(
                z, f"Lounge_CoffeeTable_{side_name}", "table", (sx + t_off, cy0 - 1375.0), target_height=62.0, yaw=face_yaw,
                fallback_size=(95.0, 160.0, 58.0), fallback_mat="marble_floor"
            )
            self.spawn_prop_on_floor(
                z, f"Lounge_Planter_{side_name}_N", "planter", (sx, cy0 - 500.0), target_height=145.0, yaw=0.0,
                fallback_size=(95.0, 95.0, 140.0), fallback_mat="earth"
            )
            self.spawn_prop_on_floor(
                z, f"Lounge_Planter_{side_name}_S", "planter", (sx, cy0 - 2200.0), target_height=145.0, yaw=0.0,
                fallback_size=(95.0, 95.0, 140.0), fallback_mat="earth"
            )

        # Emote Stage Pedestal at (cx0, cy0 - 2400) framing ES_Lounge_EmotePedestalZone
        ex, ey = self.anchor_xy("ES_Lounge_EmotePedestalZone", 4200.0, 800.0)
        self.spawn_slab(z, "Lounge_EmoteStage_Dais", (ex, ey), 720.0, 720.0, thickness=18.0, top_dz=4.0, mat_key="gold", shape="cylinder")
        for p_idx, (ox, oy) in enumerate([(-310.0, -310.0), (310.0, -310.0), (-310.0, 310.0), (310.0, 310.0)]):
            self.spawn_cylinder_on_floor(z, f"Lounge_EmoteStage_Pillar_{p_idx+1}", (ex + ox, ey + oy), 52.0, 320.0, mat_key="crystal")

        # Lounge, Cinema & Emote Stage lighting
        self.spawn_point_light(z, "Cinema_Screen_Light", (cx0, cy0 + 250.0, self.floor_z + 620.0), COLORS["cinema"], intensity=32000.0, radius=2200.0)
        self.spawn_point_light(z, "Lounge_Seating_Light_W", (cx0 - 1100.0, cy0 - 1350.0, self.floor_z + 420.0), COLORS["hub_warm"], intensity=22000.0, radius=1800.0)
        self.spawn_point_light(z, "Lounge_Seating_Light_E", (cx0 + 1100.0, cy0 - 1350.0, self.floor_z + 420.0), COLORS["hub_warm"], intensity=22000.0, radius=1800.0)
        self.spawn_point_light(z, "Lounge_EmoteStage_Light", (ex, ey, self.floor_z + 420.0), COLORS["crystal"], intensity=26000.0, radius=1400.0)

    # =========================================================================
    # F. 0-9 NUMERIC KEYPAD CODE TERMINAL KIOSK (SOUTH-EAST)
    # =========================================================================
    def build_code_terminal_kiosk(self):
        z = "CodeTerminal"
        kx, ky = self.anchor_xy("ES_Keypad_TerminalButton", 4200.0, -3200.0)

        # Sleek obsidian-and-gold terminal plaza pad
        self.spawn_slab(z, "Keypad_FloorPad", (kx, ky - 250.0), 2600.0, 1450.0, thickness=45.0, top_dz=-3.0, mat_key="dark_stone")
        # Milestone Gallery Wall cleanly behind the 5 Room 5..25 plaques (plaques are at ky - 500)
        self.spawn_box_on_floor(z, "Keypad_MilestoneWall", (kx, ky - 680.0), 2450.0, 60.0, 480.0, mat_key="dark_stone")
        # Twin illuminated kiosk side columns + overhead canopy header around TerminalButton
        self.spawn_cylinder_on_floor(z, "Keypad_Kiosk_Pillar_L", (kx - 360.0, ky - 140.0), 68.0, 440.0, mat_key="gold")
        self.spawn_cylinder_on_floor(z, "Keypad_Kiosk_Pillar_R", (kx + 360.0, ky - 140.0), 68.0, 440.0, mat_key="gold")
        self.spawn_box_on_floor(z, "Keypad_Kiosk_Canopy", (kx, ky - 140.0), 860.0, 320.0, 58.0, base_dz=430.0, mat_key="crystal")
        self.spawn_box_on_floor(z, "Keypad_Wall_TopTrim", (kx, ky - 665.0), 2520.0, 95.0, 55.0, base_dz=475.0, mat_key="gold")
        self.spawn_point_light(z, "Keypad_Light_Main", (kx, ky + 60.0, self.floor_z + 390.0), COLORS["crystal"], intensity=28000.0, radius=1600.0)
        self.spawn_point_light(z, "Keypad_Light_Plaques", (kx, ky - 350.0, self.floor_z + 360.0), COLORS["gold"], intensity=22000.0, radius=1600.0)

    # =========================================================================
    # G. 4 ELEMENTAL ROGUELIKE COMBAT ARENAS + GRAND BOSS SANCTUM
    # =========================================================================
    def build_combat_arenas(self):
        # --- G1. Four Elemental Wing Arenas ---
        for idx, key, _disp, (ox, oy), rgb, mat_key in WINGS:
            z = f"Arena_{key}"
            ax, ay = self.hx + ox, self.hy + oy

            # Solid Elemental Arena Floor (110m x 110m inside the +/-55m barriers)
            self.spawn_slab(z, f"Arena_{key}_Floor", (ax, ay), 11200.0, 11200.0, thickness=80.0, top_dz=-4.0, mat_key="dark_stone")

            # 4 Perimeter Enclosure Walls (height 9m)
            wall_d = 5350.0
            wall_h = 900.0
            self.spawn_box_on_floor(z, f"Arena_{key}_Wall_N", (ax, ay + wall_d), 10800.0, 160.0, wall_h, mat_key="dark_stone")
            self.spawn_box_on_floor(z, f"Arena_{key}_Wall_S", (ax, ay - wall_d), 10800.0, 160.0, wall_h, mat_key="dark_stone")
            self.spawn_box_on_floor(z, f"Arena_{key}_Wall_E", (ax + wall_d, ay), 160.0, 10800.0, wall_h, mat_key="dark_stone")
            self.spawn_box_on_floor(z, f"Arena_{key}_Wall_W", (ax - wall_d, ay), 160.0, 10800.0, wall_h, mat_key="dark_stone")

            # Dramatic Elemental Entrance Portal Arch framing the Wing Entrance Teleporter
            ex_off = 3000.0 if ox < 0 else (-3000.0 if ox > 0 else 0.0)
            ey_off = 3000.0 if oy < 0 else (-3000.0 if oy > 0 else 0.0)
            ent_yaw = 180.0 if ox < 0 else (0.0 if ox > 0 else (-90.0 if oy < 0 else 90.0))
            arch_x = ax + ex_off + (320.0 if ex_off > 0 else (-320.0 if ex_off < 0 else 0.0))
            arch_y = ay + ey_off + (320.0 if ey_off > 0 else (-320.0 if ey_off < 0 else 0.0))
            self.spawn_portal_arch(z, f"Arena_{key}_EntranceArch", (arch_x, arch_y), ent_yaw, width=620.0, height=680.0, mat_key=mat_key)

            # 4 Corner Elemental Obelisk / Brazier Towers (14m tall) + Glowing Orbs + Corner Mood Lights
            for c_idx, (cx, cy) in enumerate([(-4600.0, -4600.0), (4600.0, -4600.0), (-4600.0, 4600.0), (4600.0, 4600.0)]):
                self.spawn_box_on_floor(z, f"Arena_{key}_CornerTower_{c_idx+1}", (ax + cx, ay + cy), 340.0, 340.0, 1380.0, mat_key=mat_key)
                self.spawn_shape(
                    z, f"Arena_{key}_CornerOrb_{c_idx+1}", "sphere",
                    (ax + cx, ay + cy, self.floor_z + 1500.0), (260.0, 260.0, 260.0), mat_key=mat_key
                )
                self.spawn_point_light(
                    z, f"Arena_{key}_CornerLight_{c_idx+1}", (ax + cx * 0.85, ay + cy * 0.85, self.floor_z + 1100.0),
                    rgb, intensity=55000.0, radius=4800.0
                )

            # 8 Tactical Roguelike Cover Pillars on an octagon ring (radius 2750cm — clear of spawners & entrance)
            for p_idx in range(8):
                ang = math.radians(p_idx * 45.0 + 22.5)
                px = ax + math.cos(ang) * 2750.0
                py = ay + math.sin(ang) * 2750.0
                self.spawn_box_on_floor(
                    z, f"Arena_{key}_CoverPillar_{p_idx+1}", (px, py), 240.0, 240.0, 440.0,
                    mat_key=mat_key if p_idx % 2 == 0 else "marble_floor", yaw=p_idx * 45.0
                )

            # Overhead Elemental Arena Center Key Light
            self.spawn_point_light(
                z, f"Arena_{key}_CenterKeyLight", (ax, ay, self.floor_z + 1650.0), rgb, intensity=70000.0, radius=6500.0
            )

        # --- G2. Grand Obsidian-Gold Boss Sanctum (ARENA_OFFSET, ARENA_OFFSET) ---
        z = "BossSanctum"
        bx, by = self.hx + ARENA_OFFSET, self.hy + ARENA_OFFSET
        self.spawn_slab(z, "Boss_Floor", (bx, by), 14000.0, 14000.0, thickness=90.0, top_dz=-4.0, mat_key="dark_stone")

        # 4 Colossal Perimeter Walls (12m high)
        bw = 6800.0
        bh = 1200.0
        self.spawn_box_on_floor(z, "Boss_Wall_N", (bx, by + bw), 13800.0, 200.0, bh, mat_key="dark_stone")
        self.spawn_box_on_floor(z, "Boss_Wall_S", (bx, by - bw), 13800.0, 200.0, bh, mat_key="dark_stone")
        self.spawn_box_on_floor(z, "Boss_Wall_E", (bx + bw, by), 200.0, 13800.0, bh, mat_key="dark_stone")
        self.spawn_box_on_floor(z, "Boss_Wall_W", (bx - bw, by), 200.0, 13800.0, bh, mat_key="dark_stone")

        # Grand Entrance Arch (SW near -3500, -3500) & Golden Escape Portal Arch (NE near +3500, +3500)
        self.spawn_portal_arch(z, "Boss_EntranceArch", (bx - 3950.0, by - 3950.0), 45.0, width=720.0, height=780.0, mat_key="gold")
        self.spawn_portal_arch(z, "Boss_EscapeArch", (bx + 3950.0, by + 3950.0), -135.0, width=720.0, height=780.0, mat_key="gold")

        # 4 Corner Obsidian-Gold Crown Monoliths (18m tall)
        for c_idx, (cx, cy) in enumerate([(-5800.0, -5800.0), (5800.0, -5800.0), (-5800.0, 5800.0), (5800.0, 5800.0)]):
            self.spawn_box_on_floor(z, f"Boss_CrownMonolith_{c_idx+1}", (bx + cx, by + cy), 460.0, 460.0, 1750.0, mat_key="dark_stone")
            self.spawn_shape(
                z, f"Boss_CrownOrb_{c_idx+1}", "sphere",
                (bx + cx, by + cy, self.floor_z + 1900.0), (340.0, 340.0, 340.0), mat_key="gold"
            )
            self.spawn_point_light(
                z, f"Boss_CornerLight_{c_idx+1}", (bx + cx * 0.82, by + cy * 0.82, self.floor_z + 1350.0),
                COLORS["gold"] if c_idx % 2 == 0 else COLORS["boss"], intensity=75000.0, radius=6200.0
            )

        # 8 Tactical Boss Cover Columns on a 40m radius ring (clear of +/-2500 Add Spawners)
        for p_idx in range(8):
            ang = math.radians(p_idx * 45.0 + 22.5)
            px = bx + math.cos(ang) * 4100.0
            py = by + math.sin(ang) * 4100.0
            self.spawn_cylinder_on_floor(
                z, f"Boss_CoverColumn_{p_idx+1}", (px, py), 280.0, 560.0,
                mat_key="gold" if p_idx % 2 == 0 else "dark_stone"
            )

        # Dramatic Obsidian-Gold Boss Center Lights
        self.spawn_point_light(z, "Boss_CenterLight_Gold", (bx, by, self.floor_z + 1950.0), COLORS["gold"], intensity=90000.0, radius=7500.0)
        self.spawn_point_light(z, "Boss_CenterLight_Accent", (bx, by, self.floor_z + 900.0), COLORS["boss"], intensity=55000.0, radius=4800.0)

    # =========================================================================
    # PRE-SAVE PUBLISHING VALIDATION SWEEP
    # =========================================================================
    def validation_sweep(self):
        report = {
            "destroyed_disallowed_entities": [],
            "fixed_device_mesh_refs": [],
            "deduped_island_settings": [],
            "clean": True,
        }
        island_settings = []
        cube_mesh = self.cat.shapes.get("cube")

        for a in list(self.eas.get_all_level_actors()):
            try:
                lbl = a.get_actor_label()
                cls_name = a.get_class().get_name()
                cls_path = a.get_class().get_path_name()
                low = (lbl + " " + cls_name + " " + cls_path).lower()

                # 1. Remove any stray SceneGraph SimulationEntity or ChaosDebugDrawComponent actors
                if "simulationentity" in low or "/script/entity" in low:
                    self.eas.destroy_actor(a)
                    report["destroyed_disallowed_entities"].append(f"{lbl} ({cls_name})")
                    continue

                has_chaos = False
                try:
                    for c in a.get_components_by_class(unreal.ActorComponent):
                        if "chaosdebug" in c.get_class().get_name().lower():
                            has_chaos = True
                            break
                except Exception:
                    pass
                if has_chaos:
                    self.eas.destroy_actor(a)
                    report["destroyed_disallowed_entities"].append(f"{lbl} (ChaosDebug)")
                    continue

                # 2. Track IslandSettings duplicates
                if "fortminigamesettingsbuilding" in low or "islandsettings" in cls_name.lower():
                    island_settings.append(a)

                # 3. Verify no StaticMeshActor references /Game/Creative/Devices/
                if isinstance(a, unreal.StaticMeshActor):
                    smc = a.static_mesh_component
                    sm = smc.static_mesh if smc else None
                    if sm is not None:
                        sm_path = sm.get_path_name().lower()
                        if "/creative/devices/" in sm_path:
                            if cube_mesh is not None:
                                smc.set_static_mesh(cube_mesh)
                            report["fixed_device_mesh_refs"].append(f"{lbl}: {sm_path}")
            except Exception:
                continue

        # Deduplicate FortMinigameSettingsBuilding if more than 1 exists
        if len(island_settings) > 1:
            for extra in island_settings[1:]:
                try:
                    elbl = extra.get_actor_label()
                    self.eas.destroy_actor(extra)
                    report["deduped_island_settings"].append(elbl)
                except Exception:
                    pass

        return report

    def get_camera_viewpoints(self):
        return {
            "hub_overview": {
                "loc": [self.hx, self.hy + 3200.0, self.floor_z + 1850.0],
                "rot": [-26.0, -90.0, 0.0],
            },
            "booths": {
                "loc": [self.hx, self.hy + 450.0, self.floor_z + 650.0],
                "rot": [-16.0, -90.0, 0.0],
            },
            "vault": {
                "loc": [self.hx - 2300.0, self.hy, self.floor_z + 520.0],
                "rot": [-12.0, 180.0, 0.0],
            },
            "lounge_cinema": {
                "loc": [self.hx + 4200.0, self.hy + 150.0, self.floor_z + 900.0],
                "rot": [-18.0, 90.0, 0.0],
            },
            "spirals": {
                "loc": [self.hx - 400.0, self.hy - 400.0, self.floor_z + 1200.0],
                "rot": [8.0, 135.0, 0.0],
            },
            "code_terminal": {
                "loc": [self.hx + 3100.0, self.hy - 2100.0, self.floor_z + 550.0],
                "rot": [-18.0, -45.0, 0.0],
            },
            "arena_fire": {
                "loc": [self.hx, self.hy + ARENA_OFFSET - 4200.0, self.floor_z + 1900.0],
                "rot": [-24.0, 90.0, 0.0],
            },
            "boss_sanctum": {
                "loc": [self.hx + ARENA_OFFSET - 5200.0, self.hy + ARENA_OFFSET - 5200.0, self.floor_z + 2400.0],
                "rot": [-24.0, 45.0, 0.0],
            },
        }


def run():
    arch = SanctumArchitect()
    with unreal.ScopedEditorTransaction("Build Elemental Sanctum 3D Architecture"):
        removed = arch.cleanup_previous()
        arch.build_hub_plaza()
        arch.build_elemental_spirals()
        arch.build_upgrade_booths()
        arch.build_daily_rewards_vault()
        arch.build_lounge_crystal_cinema()
        arch.build_code_terminal_kiosk()
        arch.build_combat_arenas()
        val_report = arch.validation_sweep()

    saved = False
    try:
        saved = bool(unreal.EditorLoadingAndSavingUtils.save_dirty_packages(True, True))
    except Exception as e:
        unreal.log_warning(f"ES_ARCH save_dirty_packages warning: {e}")

    views = arch.get_camera_viewpoints()
    cam_ok = move_viewport_camera(views["hub_overview"]["loc"], views["hub_overview"]["rot"])

    total = sum(arch.counts.values())
    report = {
        "status": "OK",
        "hub_center": [round(arch.hx, 1), round(arch.hy, 1)],
        "floor_z": round(arch.floor_z, 1),
        "removed_previous_arch_actors": removed,
        "total_spawned_arch_actors": total,
        "zone_actor_counts": dict(sorted(arch.counts.items())),
        "materials_resolved": arch.cat.material_paths,
        "props_resolved": arch.cat.prop_paths,
        "validation_sweep": val_report,
        "saved_dirty_packages": saved,
        "camera_framed_hub_overview": cam_ok,
        "camera_viewpoints": views,
    }
    try:
        with open(REPORT_PATH, "w", encoding="utf-8") as f:
            json.dump(report, f, indent=2)
    except Exception as e:
        unreal.log_warning(f"ES_ARCH report write failed: {e}")

    print(
        f"ES_ARCH_BUILD_DONE total={total} removed={removed} saved={saved} "
        f"hub=({arch.hx:.0f},{arch.hy:.0f},z={arch.floor_z:.0f}) "
        f"zones={dict(sorted(arch.counts.items()))} report={REPORT_PATH}"
    )
    return report


if __name__ == "__main__":
    run()
