"""Ludo: Heist -- Battle Royale: stylised 2.5D asset pipeline (Blender 4.2+ / 5.x).

Builds every 3D prop from code, exports .glb files for Godot, and renders the
transparent PNG UI icons (crew avatars, coin, loot, gadgets) used by the HUD.

The board itself is generated from board.json, so the 3D tiles always match the
rules graph (tile objects are named Tile_<id>, bases Base_<seat>, etc.).

Run (from repo root):
  "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" -b --factory-startup \
      --python tools/blender/generate_heist_assets.py -- [--models] [--icons]
With no flags both models and icons are produced.

Axis note: Blender is Z-up; glTF export converts to Godot Y-up as
  Godot (x, y, z) = Blender (x, z, -y).  Board json pos [x, z] -> Blender (x, -z).
"""
import bpy
import bmesh
import json
import math
import os
import sys

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MODEL_DIR = os.path.join(ROOT, "client", "assets", "models")
ICON_DIR = os.path.join(ROOT, "client", "assets", "ui", "icons")
BOARD_JSON = os.path.join(ROOT, "client", "data", "board.json")
os.makedirs(MODEL_DIR, exist_ok=True)
os.makedirs(ICON_DIR, exist_ok=True)

CREWS = {
    "blue": (0.10, 0.42, 0.88),
    "green": (0.12, 0.66, 0.30),
    "yellow": (0.98, 0.72, 0.06),
    "red": (0.86, 0.16, 0.14),
}

TILE_TOP = 0.22       # Godot Board3DBuilder.TILE_TOP_Y
BASE_TOP = 0.28
CENTER_TOP = 0.40


# ----------------------------------------------------------------------------
# Generic helpers
# ----------------------------------------------------------------------------

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name, color, roughness=0.6, metallic=0.0, emission=None, strength=0.0, alpha=1.0):
    mat = bpy.data.materials.get(name)
    if mat is not None:
        return mat
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission is not None and strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
        try:
            mat.surface_render_method = 'BLENDED'
        except AttributeError:
            mat.blend_method = 'BLEND'
    return mat


def finish(obj, mat=None, smooth=True, sharp_angle=None):
    if mat is not None:
        obj.data.materials.clear()
        obj.data.materials.append(mat)
    if smooth:
        for p in obj.data.polygons:
            p.use_smooth = True
        if sharp_angle is not None and hasattr(obj.data, "set_sharp_from_angle"):
            obj.data.set_sharp_from_angle(angle=sharp_angle)
    return obj


def apply_bevel(obj, width, segments=3, angle=math.radians(40)):
    mod = obj.modifiers.new(name="Bevel", type='BEVEL')
    mod.width = width
    mod.segments = segments
    mod.limit_method = 'ANGLE'
    mod.angle_limit = angle
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


def add_sphere(name, radius, loc, scale=(1, 1, 1), mat=None, segs=24, rings=14):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=rings, radius=radius, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    return finish(obj, mat)


def add_cyl(name, radius, depth, loc, rot=(0, 0, 0), scale=(1, 1, 1), mat=None, verts=24, bevel=0.0):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    if bevel > 0:
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        apply_bevel(obj, bevel, 2)
    return finish(obj, mat, sharp_angle=math.radians(50))


def add_cone(name, r1, r2, depth, loc, rot=(0, 0, 0), mat=None, verts=24):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    return finish(obj, mat, sharp_angle=math.radians(50))


def add_box(name, size, loc, rot=(0, 0, 0), mat=None, bevel=0.03, segments=3):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0.0:
        apply_bevel(obj, bevel, segments)
    return finish(obj, mat, sharp_angle=math.radians(35))


def add_torus(name, major_r, minor_r, loc, rot=(0, 0, 0), scale=(1, 1, 1), mat=None, major_seg=32, minor_seg=12):
    bpy.ops.mesh.primitive_torus_add(major_segments=major_seg, minor_segments=minor_seg,
                                     major_radius=major_r, minor_radius=minor_r, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    return finish(obj, mat)


def poly_prism(name, pts, z0, z1, mat=None, bevel=0.0, segments=3, origin=(0.0, 0.0)):
    """Extrude a closed 2D polygon (Blender XY, relative to origin) between z0..z1."""
    area = 0.0
    for i in range(len(pts)):
        x0, y0 = pts[i]
        x1, y1 = pts[(i + 1) % len(pts)]
        area += x0 * y1 - x1 * y0
    if area < 0:
        pts = list(reversed(pts))
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bot = [bm.verts.new((x, y, z0)) for x, y in pts]
    top = [bm.verts.new((x, y, z1)) for x, y in pts]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(obj)
    obj.location = (origin[0], origin[1], 0.0)
    for o in bpy.context.selected_objects:
        o.select_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    if bevel > 0.0:
        apply_bevel(obj, bevel, segments)
    return finish(obj, mat, sharp_angle=math.radians(35))


def rounded_rect(hx, hy, r, seg=8):
    r = min(r, hx, hy)
    pts = []
    corners = [(hx - r, hy - r, 0.0), (-hx + r, hy - r, 90.0), (-hx + r, -hy + r, 180.0), (hx - r, -hy + r, 270.0)]
    for cx, cy, a0 in corners:
        for i in range(seg + 1):
            a = math.radians(a0 + 90.0 * i / seg)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def join(objs, name):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return obj


def export_glb(filename):
    for o in bpy.context.scene.objects:
        o.select_set(o.type == 'MESH' or o.type == 'EMPTY')
    path = os.path.join(MODEL_DIR, filename)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True,
                              export_apply=True, export_yup=True, export_materials='EXPORT')
    print(f"[EXPORTED] {path}")


def bxy(p):
    """Board json [x, z] (Godot) -> Blender XY."""
    return (float(p[0]), -float(p[1]))


# ----------------------------------------------------------------------------
# Icon rendering (EEVEE, transparent background)
# ----------------------------------------------------------------------------

def setup_render(size=256):
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.resolution_x = size
    sc.render.resolution_y = size
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    sc.view_settings.view_transform = 'Standard'
    sc.view_settings.look = 'None'
    try:
        sc.eevee.taa_render_samples = 24
    except AttributeError:
        pass
    world = bpy.data.worlds.new("IconWorld")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.6, 0.72, 1.0)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.32
    sc.world = world


def add_icon_lights():
    key = bpy.data.lights.new("Key", 'SUN')
    key.energy = 2.6
    ko = bpy.data.objects.new("Key", key)
    ko.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35))
    bpy.context.collection.objects.link(ko)
    rim = bpy.data.lights.new("Rim", 'SUN')
    rim.energy = 1.1
    rim.color = (0.75, 0.85, 1.0)
    ro = bpy.data.objects.new("Rim", rim)
    ro.rotation_euler = (math.radians(-60), math.radians(0), math.radians(160))
    bpy.context.collection.objects.link(ro)


def mesh_bbox():
    mn = [1e9] * 3
    mx = [-1e9] * 3
    for o in bpy.context.scene.objects:
        if o.type != 'MESH' or o.hide_render:
            continue
        for c in o.bound_box:
            w = o.matrix_world @ __import__("mathutils").Vector(c)
            for i in range(3):
                mn[i] = min(mn[i], w[i])
                mx[i] = max(mx[i], w[i])
    return mn, mx


def render_icon(filename, elev=22.0, azim=-30.0, pad=1.18, target=None, ortho=None, size=256, circle_mask=False):
    from mathutils import Vector
    setup_render(size)
    add_icon_lights()
    mn, mx = mesh_bbox()
    c = Vector(target) if target else Vector(((mn[0] + mx[0]) / 2, (mn[1] + mx[1]) / 2, (mn[2] + mx[2]) / 2))
    ext = max(mx[0] - mn[0], mx[1] - mn[1], mx[2] - mn[2])
    cam_data = bpy.data.cameras.new("IconCam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = ortho if ortho else ext * pad
    cam = bpy.data.objects.new("IconCam", cam_data)
    bpy.context.collection.objects.link(cam)
    e = math.radians(elev)
    a = math.radians(azim)
    d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    cam.location = c + d * 10.0
    cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.scene.camera = cam
    path = os.path.join(ICON_DIR, filename)
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    if circle_mask:
        img = bpy.data.images.load(path)
        w, h = img.size
        px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
        yy, xx = np.mgrid[0:h, 0:w]
        r = np.hypot(xx - (w - 1) / 2.0, yy - (h - 1) / 2.0)
        edge = np.clip((w * 0.5 - 1.0 - r), 0.0, 1.0)
        px[..., 3] *= edge
        img.pixels[:] = px.ravel()
        img.filepath_raw = path
        img.file_format = 'PNG'
        img.save()
    print(f"[ICON] {path}")


# ----------------------------------------------------------------------------
# Characters
# ----------------------------------------------------------------------------

def build_thief(crew_key, crew_rgb, has_beard=False):
    clear_scene()
    m_crew = make_mat("CrewColor", crew_rgb, roughness=0.62)
    m_crew_dark = make_mat("CrewDark", tuple(c * 0.68 for c in crew_rgb), roughness=0.7)
    m_skin = make_mat("Skin", (0.96, 0.70, 0.54), roughness=0.55)
    m_dark = make_mat("DarkCloth", (0.09, 0.10, 0.14), roughness=0.7)
    m_pants = make_mat("Pants", (0.20, 0.24, 0.32), roughness=0.75)
    m_gold = make_mat("Gold", (1.0, 0.74, 0.16), roughness=0.3, metallic=0.6)
    m_white = make_mat("EyeWhite", (1.0, 1.0, 1.0), roughness=0.3)
    m_pupil = make_mat("Pupil", (0.03, 0.03, 0.05), roughness=0.3)
    m_beard = make_mat("Beard", (0.36, 0.20, 0.10), roughness=0.85)
    m_bag = make_mat("Backpack", (0.22, 0.24, 0.30), roughness=0.7)

    # Crew-coloured stand disc keeps tokens readable from the high camera
    add_cyl("Stand", 0.31, 0.07, (0, 0, 0.035), mat=m_crew_dark, verts=32, bevel=0.02)
    add_cyl("StandTop", 0.27, 0.02, (0, 0, 0.075), mat=m_crew, verts=32)

    for sx in (-0.09, 0.09):
        add_sphere(f"Boot{sx}", 0.075, (sx, -0.03, 0.13), scale=(1.0, 1.35, 0.72), mat=m_dark)
        add_cyl(f"Leg{sx}", 0.06, 0.14, (sx, 0.0, 0.2), mat=m_pants)
    add_sphere("Torso", 0.2, (0, 0, 0.38), scale=(1.0, 0.86, 1.05), mat=m_crew)
    add_cyl("Belt", 0.19, 0.05, (0, 0, 0.28), mat=m_dark, verts=28)
    add_box("Buckle", (0.07, 0.04, 0.05), (0, -0.175, 0.28), mat=m_gold, bevel=0.01)
    add_box("Backpack", (0.26, 0.13, 0.24), (0, 0.17, 0.41), mat=m_bag, bevel=0.045)
    for sx in (-1, 1):
        add_box(f"Strap{sx}", (0.035, 0.03, 0.2), (sx * 0.09, -0.16, 0.43), mat=m_dark, bevel=0.01)
        add_cyl(f"Arm{sx}", 0.055, 0.2, (sx * 0.205, -0.01, 0.37), rot=(0.15, sx * 0.38, 0), mat=m_crew)
        add_sphere(f"Glove{sx}", 0.065, (sx * 0.245, -0.04, 0.265), mat=m_dark)

    # Big chibi head
    add_sphere("Head", 0.27, (0, 0, 0.72), scale=(1.0, 0.95, 1.02), mat=m_skin, segs=32, rings=18)
    for sx in (-0.262, 0.262):
        add_sphere(f"Ear{sx}", 0.055, (sx, 0.01, 0.71), scale=(0.6, 1, 1), mat=m_skin)
    # Bandit mask band across the eyes
    add_cyl("MaskBand", 0.274, 0.095, (0, 0, 0.735), scale=(1.0, 0.95, 1.0), mat=m_dark, verts=40)
    for sx in (-0.092, 0.092):
        add_sphere(f"EyeW{sx}", 0.06, (sx, -0.255, 0.738), scale=(1.0, 0.45, 0.85), mat=m_white)
        add_sphere(f"Pupil{sx}", 0.031, (sx + (0.012 if sx > 0 else -0.004), -0.283, 0.736), scale=(1.0, 0.5, 1.15), mat=m_pupil)
        add_box(f"Brow{sx}", (0.1, 0.03, 0.026), (sx, -0.25, 0.808), rot=(0, (-0.22 if sx > 0 else 0.22), 0), mat=m_dark, bevel=0.01)
    add_sphere("Nose", 0.045, (0, -0.272, 0.672), scale=(1.1, 0.85, 0.85), mat=m_skin)
    smile = add_torus("Smile", 0.06, 0.013, (0, -0.25, 0.63), rot=(math.radians(80), 0, 0), scale=(1.0, 1.0, 0.6), mat=m_pupil, major_seg=24, minor_seg=6)
    bpy.ops.object.mode_set(mode='EDIT')
    bm = bmesh.from_edit_mesh(smile.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y > 0.004], context='VERTS')
    bmesh.update_edit_mesh(smile.data)
    bpy.ops.object.mode_set(mode='OBJECT')
    if has_beard:
        add_sphere("Beard", 0.2, (0, -0.07, 0.58), scale=(1.15, 0.95, 0.7), mat=m_beard)
        add_sphere("Mustache", 0.06, (0, -0.258, 0.645), scale=(1.8, 0.6, 0.5), mat=m_beard)

    # Knit beanie: dome above the brows + rolled cuff (crew colour reads from above)
    beanie = add_sphere("Beanie", 0.29, (0, 0.0, 0.85), scale=(1.0, 0.98, 0.9), mat=m_crew, segs=32, rings=18)
    bpy.ops.object.mode_set(mode='EDIT')
    bm = bmesh.from_edit_mesh(beanie.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -0.03], context='VERTS')
    bmesh.update_edit_mesh(beanie.data)
    bpy.ops.object.mode_set(mode='OBJECT')
    add_torus("BeanieCuff", 0.272, 0.058, (0, 0, 0.855), mat=m_crew_dark, major_seg=40, minor_seg=12)
    add_sphere("BeanieRib", 0.04, (0, -0.02, 1.11), mat=m_crew_dark, segs=12, rings=8)

    export_glb(f"thief_{crew_key}.glb")
    return m_crew


def render_thief_avatar(crew_key, crew_rgb):
    # Portrait disc behind the head, then crop to a circle
    m_bg = make_mat("AvatarBG", tuple(min(1.0, c * 0.85 + 0.12) for c in crew_rgb), roughness=0.8)
    add_cyl("AvatarDisc", 0.6, 0.02, (0, 0.6, 0.66), rot=(math.pi / 2, 0, 0), mat=m_bg, verts=48)
    render_icon(f"avatar_{crew_key}.png", elev=6.0, azim=-14.0, target=(0, 0, 0.7), ortho=0.95, circle_mask=True)


# ----------------------------------------------------------------------------
# Treasure, gadgets and pickups
# ----------------------------------------------------------------------------

def build_coin_parts(loc=(0, 0, 0), rot=(0, 0, 0), name="Coin", r=0.16):
    m_gold = make_mat("CoinGold", (1.0, 0.74, 0.12), roughness=0.28, metallic=0.75, emission=(1.0, 0.6, 0.05), strength=0.15)
    m_inner = make_mat("CoinInner", (0.95, 0.62, 0.08), roughness=0.35, metallic=0.7)
    a = add_cyl(name, r, r * 0.28, loc, rot=rot, mat=m_gold, verts=32, bevel=r * 0.08)
    return a, m_inner


def build_coin():
    clear_scene()
    c, m_inner = build_coin_parts((0, 0, 0.03), name="Coin", r=0.16)
    add_cyl("CoinFace", 0.115, 0.05, (0, 0, 0.03), mat=m_inner, verts=32)
    export_glb("coin.glb")


def build_gold_bag():
    clear_scene()
    m_bag = make_mat("Burlap", (0.66, 0.44, 0.24), roughness=0.85)
    m_rope = make_mat("GreenRope", (0.16, 0.62, 0.24), roughness=0.7)
    m_gold = make_mat("CoinGold", (1.0, 0.74, 0.12), roughness=0.28, metallic=0.75, emission=(1.0, 0.6, 0.05), strength=0.15)
    m_sign = make_mat("BagSign", (0.45, 0.28, 0.12), roughness=0.8)
    add_sphere("Sack", 0.24, (0, 0, 0.22), scale=(1.05, 1.0, 0.95), mat=m_bag)
    add_cone("Neck", 0.13, 0.09, 0.1, (0, 0, 0.42), mat=m_bag)
    add_torus("Rope", 0.1, 0.028, (0, 0, 0.42), mat=m_rope)
    add_cone("Ruffle", 0.08, 0.16, 0.1, (0, 0, 0.5), mat=m_bag)
    for i, pos in enumerate([(0, 0, 0.53), (-0.05, -0.04, 0.535), (0.06, 0.03, 0.535), (0.22, -0.15, 0.02), (-0.2, -0.16, 0.02), (0.05, -0.27, 0.02)]):
        add_cyl(f"Coin{i}", 0.06, 0.025, pos, rot=(0.25 * (i % 2), 0.2 * i, 0), mat=m_gold, verts=20)
    export_glb("gold_bag.glb")


def build_diamond_chest():
    clear_scene()
    m_wood = make_mat("ChestPurple", (0.42, 0.24, 0.72), roughness=0.5)
    m_gold = make_mat("ChestGold", (1.0, 0.76, 0.2), roughness=0.25, metallic=0.75)
    m_cyan = make_mat("GemCyan", (0.2, 0.9, 1.0), roughness=0.1, emission=(0.1, 0.8, 1.0), strength=1.2)
    m_pink = make_mat("GemPink", (1.0, 0.3, 0.85), roughness=0.1, emission=(0.95, 0.2, 0.8), strength=0.9)
    add_box("Base", (0.5, 0.36, 0.24), (0, 0, 0.12), mat=m_wood, bevel=0.03)
    add_box("Rim", (0.53, 0.39, 0.05), (0, 0, 0.24), mat=m_gold, bevel=0.012)
    for sx in (-0.2, 0.2):
        add_box(f"Band{sx}", (0.05, 0.38, 0.25), (sx, 0, 0.12), mat=m_gold, bevel=0.01)
    add_box("Lid", (0.5, 0.32, 0.1), (0, 0.2, 0.38), rot=(0.9, 0, 0), mat=m_wood, bevel=0.03)
    add_box("LidRim", (0.53, 0.05, 0.12), (0, 0.255, 0.43), rot=(0.9, 0, 0), mat=m_gold, bevel=0.01)
    for i, (pos, mat) in enumerate([((0, -0.03, 0.3), m_cyan), ((-0.13, -0.05, 0.28), m_pink), ((0.13, -0.04, 0.29), m_cyan), ((0.03, 0.07, 0.31), m_pink), ((-0.06, 0.04, 0.33), m_cyan)]):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.1, location=pos)
        d = bpy.context.active_object
        d.name = f"Gem{i}"
        d.data.materials.append(mat)
    add_box("Lock", (0.08, 0.03, 0.1), (0, -0.19, 0.2), mat=m_gold, bevel=0.01)
    export_glb("diamond_chest.glb")


def build_royal_treasure_chest():
    clear_scene()
    m_gold = make_mat("RoyalGold", (1.0, 0.76, 0.14), roughness=0.22, metallic=0.8, emission=(1.0, 0.65, 0.08), strength=0.25)
    m_wood = make_mat("RoyalWood", (0.62, 0.30, 0.12), roughness=0.55)
    m_dark = make_mat("Keyhole", (0.14, 0.08, 0.03), roughness=0.5)
    m_ruby = make_mat("Ruby", (0.95, 0.12, 0.22), roughness=0.1, emission=(0.95, 0.1, 0.18), strength=1.0)
    m_sapph = make_mat("Sapphire", (0.15, 0.45, 1.0), roughness=0.1, emission=(0.1, 0.4, 1.0), strength=0.8)
    add_box("Body", (0.74, 0.52, 0.38), (0, 0, 0.19), mat=m_wood, bevel=0.04)
    add_cyl("Lid", 0.26, 0.74, (0, 0, 0.38), rot=(0, math.pi / 2, 0), scale=(1, 1.0, 1), mat=m_wood, verts=28)
    for sx in (-0.37, 0.37):
        add_cyl(f"LidCap{sx}", 0.275, 0.05, (sx, 0, 0.38), rot=(0, math.pi / 2, 0), mat=m_gold, verts=28)
    for sx in (-0.2, 0.2):
        add_box(f"Strap{sx}", (0.08, 0.55, 0.4), (sx, 0, 0.2), mat=m_gold, bevel=0.012)
        add_torus(f"LidStrap{sx}", 0.265, 0.03, (sx, 0, 0.38), rot=(0, math.pi / 2, 0), mat=m_gold)
    add_box("Trim", (0.78, 0.56, 0.06), (0, 0, 0.03), mat=m_gold, bevel=0.015)
    add_box("LockPlate", (0.18, 0.06, 0.2), (0, -0.27, 0.32), mat=m_gold, bevel=0.02)
    add_cyl("Keyhole", 0.025, 0.04, (0, -0.3, 0.33), rot=(math.pi / 2, 0, 0), mat=m_dark)
    # Crown on top
    add_cyl("CrownBand", 0.19, 0.1, (0, 0, 0.7), mat=m_gold, verts=28)
    for i in range(5):
        ang = i * (2 * math.pi / 5.0) + 0.3
        px, py = math.cos(ang) * 0.17, math.sin(ang) * 0.17
        add_cone(f"Spike{i}", 0.06, 0.0, 0.16, (px, py, 0.82), mat=m_gold, verts=10)
        add_sphere(f"SpikeBall{i}", 0.03, (px, py, 0.91), mat=m_gold, segs=12, rings=8)
        add_sphere(f"Jewel{i}", 0.032, (math.cos(ang) * 0.192, math.sin(ang) * 0.192, 0.7), mat=m_ruby if i % 2 else m_sapph, segs=12, rings=8)
    export_glb("royal_treasure_chest.glb")


def build_gadget_crate():
    clear_scene()
    m_wood = make_mat("CrateWood", (0.62, 0.40, 0.2), roughness=0.7)
    m_steel = make_mat("CrateSteel", (0.32, 0.38, 0.48), roughness=0.35, metallic=0.6)
    m_glow = make_mat("CrateGlow", (0.2, 0.9, 1.0), roughness=0.2, emission=(0.15, 0.85, 1.0), strength=1.6)
    add_box("Core", (0.44, 0.44, 0.4), (0, 0, 0.2), mat=m_wood, bevel=0.035)
    for z in (0.05, 0.35):
        add_box(f"Band{z}", (0.47, 0.47, 0.05), (0, 0, z), mat=m_steel, bevel=0.012)
    add_box("Plank", (0.05, 0.47, 0.32), (0, 0, 0.2), rot=(0.0, 0.0, 0.0), mat=m_steel, bevel=0.01)
    add_box("Latch", (0.12, 0.49, 0.1), (0, 0, 0.22), mat=m_glow, bevel=0.015)
    export_glb("gadget_crate.glb")


def build_dynamite_bundle():
    clear_scene()
    m_red = make_mat("DynRed", (0.92, 0.16, 0.14), roughness=0.45)
    m_tape = make_mat("DynTape", (0.14, 0.16, 0.22), roughness=0.5, metallic=0.3)
    m_screen = make_mat("DynScreen", (0.05, 0.06, 0.09), roughness=0.3)
    m_digits = make_mat("DynDigits", (1.0, 0.45, 0.1), roughness=0.2, emission=(1.0, 0.4, 0.05), strength=2.0)
    m_fuse = make_mat("Fuse", (0.85, 0.8, 0.7), roughness=0.8)
    for dy, dz in [(-0.075, 0.075), (0.075, 0.075), (0.0, 0.19), (-0.15, 0.19), (0.15, 0.19)][:3]:
        add_cyl("Stick", 0.07, 0.5, (0, dy, dz), rot=(0, math.pi / 2, 0), mat=m_red, verts=20)
    for sx in (-0.15, 0.15):
        add_box(f"Tape{sx}", (0.05, 0.3, 0.27), (sx, 0, 0.13), mat=m_tape, bevel=0.012)
    add_box("Timer", (0.2, 0.06, 0.12), (0, -0.14, 0.17), mat=m_tape, bevel=0.015)
    add_box("Screen", (0.16, 0.02, 0.07), (0, -0.172, 0.17), mat=m_screen, bevel=0.004)
    add_box("Digits", (0.12, 0.01, 0.035), (0, -0.183, 0.17), mat=m_digits, bevel=0.0)
    add_cyl("FuseWire", 0.012, 0.18, (0.27, 0, 0.26), rot=(0, 0.6, 0), mat=m_fuse, verts=8)
    export_glb("dynamite_bundle.glb")


def build_blaster():
    clear_scene()
    m_red = make_mat("BlasterRed", (0.88, 0.18, 0.26), roughness=0.45)
    m_blue = make_mat("BlasterBlue", (0.18, 0.5, 0.95), roughness=0.4)
    m_wood = make_mat("BlasterGrip", (0.5, 0.3, 0.16), roughness=0.7)
    m_gold = make_mat("BlasterGold", (1.0, 0.75, 0.2), roughness=0.3, metallic=0.6)
    m_orange = make_mat("BlasterArrow", (1.0, 0.55, 0.1), roughness=0.4, emission=(1.0, 0.45, 0.05), strength=0.4)
    add_cyl("Body", 0.1, 0.42, (0, 0, 0.34), rot=(0, math.pi / 2, 0), mat=m_red, verts=24, bevel=0.02)
    add_cone("Barrel", 0.07, 0.14, 0.2, (0.3, 0, 0.36), rot=(0, math.pi / 2, 0), mat=m_blue, verts=24)
    add_cyl("BarrelRing", 0.11, 0.05, (0.2, 0, 0.35), rot=(0, math.pi / 2, 0), mat=m_gold, verts=24)
    add_box("Grip", (0.09, 0.08, 0.24), (-0.1, 0, 0.17), rot=(0, -0.35, 0), mat=m_wood, bevel=0.025)
    add_box("Arrow", (0.12, 0.2, 0.025), (0.0, 0, 0.445), mat=m_orange, bevel=0.008)
    add_cyl("Back", 0.105, 0.04, (-0.22, 0, 0.34), rot=(0, math.pi / 2, 0), mat=m_gold, verts=24)
    export_glb("blaster.glb")


def build_smoke_bomb():
    clear_scene()
    m_can = make_mat("SmokePurple", (0.55, 0.3, 0.85), roughness=0.4, metallic=0.2)
    m_cap = make_mat("SmokeCap", (0.3, 0.32, 0.38), roughness=0.35, metallic=0.6)
    m_puff = make_mat("SmokePuff", (0.42, 0.36, 0.5), roughness=0.9)
    m_label = make_mat("SmokeLabel", (0.28, 0.14, 0.45), roughness=0.6)
    add_cyl("Can", 0.13, 0.36, (0, 0, 0.18), mat=m_can, verts=28, bevel=0.02)
    add_cyl("Label", 0.133, 0.14, (0, 0, 0.18), mat=m_label, verts=28)
    add_cyl("Cap", 0.1, 0.08, (0, 0, 0.4), mat=m_cap, verts=24, bevel=0.015)
    add_cyl("Nozzle", 0.03, 0.06, (0, 0, 0.47), mat=m_cap, verts=12)
    for i, (x, z, r) in enumerate([(0.0, 0.56, 0.06), (0.05, 0.64, 0.05), (0.0, 0.72, 0.045)]):
        add_sphere(f"Puff{i}", r, (x, 0, z), mat=m_puff, segs=12, rings=8)
    export_glb("smoke_bomb.glb")


def build_shield_emitter():
    clear_scene()
    m_base = make_mat("ShieldBase", (0.5, 0.56, 0.66), roughness=0.35, metallic=0.6)
    m_hex = make_mat("ShieldHex", (0.25, 0.92, 1.0), roughness=0.15, emission=(0.15, 0.85, 1.0), strength=2.2)
    m_core = make_mat("ShieldCore", (0.85, 1.0, 1.0), roughness=0.1, emission=(0.6, 1.0, 1.0), strength=2.5)
    m_led = make_mat("ShieldLed", (0.2, 1.0, 0.4), roughness=0.2, emission=(0.1, 1.0, 0.3), strength=2.0)
    add_cyl("Base", 0.22, 0.08, (0, 0, 0.04), mat=m_base, verts=32, bevel=0.02)
    add_cyl("Post", 0.07, 0.12, (0, 0, 0.12), mat=m_base, verts=16)
    add_cyl("Hex", 0.23, 0.07, (0, 0, 0.42), rot=(math.pi / 2, math.pi / 6, 0), mat=m_hex, verts=6, bevel=0.015)
    add_cyl("HexCore", 0.13, 0.08, (0, -0.005, 0.42), rot=(math.pi / 2, math.pi / 6, 0), mat=m_core, verts=6)
    add_box("Led", (0.06, 0.02, 0.025), (0, -0.21, 0.04), mat=m_led, bevel=0.0)
    add_torus("Arc", 0.31, 0.018, (0, 0, 0.42), rot=(math.pi / 2, 0, 0), mat=m_hex, major_seg=40, minor_seg=6)
    export_glb("shield_emitter.glb")


def build_gem_icon():
    clear_scene()
    m_gem = make_mat("Gem", (0.25, 0.85, 1.0), roughness=0.08, emission=(0.1, 0.7, 1.0), strength=0.6)
    add_cone("Crown", 0.24, 0.15, 0.1, (0, 0, 0.05), mat=m_gem, verts=8)
    add_cone("Pavilion", 0.0, 0.24, 0.26, (0, 0, -0.13), mat=m_gem, verts=8)
    for o in bpy.context.scene.objects:
        for p in o.data.polygons:
            p.use_smooth = False


# ----------------------------------------------------------------------------
# Board (generated from board.json)
# ----------------------------------------------------------------------------

def build_board():
    clear_scene()
    with open(BOARD_JSON, "r", encoding="utf-8") as f:
        board = json.load(f)
    lay = board["layout"]
    H = float(lay["platform_half_extent"])
    CR = float(lay["platform_corner_radius"])
    ts = float(lay.get("tile_size", 0.9))
    half = ts * 0.5

    m_dirt = make_mat("Dirt", (0.52, 0.38, 0.27), roughness=0.95)
    m_dirt_dark = make_mat("DirtDark", (0.42, 0.30, 0.21), roughness=0.95)
    m_grass = make_mat("Grass", (0.36, 0.56, 0.22), roughness=0.9)
    m_grass_dark = make_mat("GrassDark", (0.27, 0.44, 0.17), roughness=0.9)
    m_earth = make_mat("Earth", (0.30, 0.20, 0.14), roughness=0.95)
    m_tile = make_mat("Tile", (0.96, 0.92, 0.82), roughness=0.7)
    m_curb = make_mat("Curb", (0.62, 0.48, 0.36), roughness=0.9)
    m_base = make_mat("BasePlate", (0.8, 0.8, 0.8), roughness=0.6)
    m_pad = make_mat("BasePad", (0.5, 0.5, 0.5), roughness=0.7)
    m_stone = make_mat("DaisStone", (0.56, 0.46, 0.38), roughness=0.85)
    m_dais = make_mat("DaisGold", (0.98, 0.74, 0.22), roughness=0.35, metallic=0.5)

    # ---- Layered plateau: dirt deck, grass shoulder, earth cliff ----
    poly_prism("PlatformDirt", rounded_rect(H, H, CR, 10), -0.35, 0.0, m_dirt, bevel=0.12)
    poly_prism("PlatformGrass", rounded_rect(H + 0.35, H + 0.35, CR + 0.35, 10), -0.75, -0.12, m_grass, bevel=0.18)
    poly_prism("PlatformEarth", rounded_rect(H + 0.25, H + 0.25, CR + 0.25, 10), -1.9, -0.7, m_earth, bevel=0.1)

    # ---- Path bed (soft darker curb under the ring + lanes) for a crisp path silhouette ----
    R = float(lay["ring_half_extent"])
    hs = float(lay["straight_half_length"])
    cr = float(lay["corner_radius"])
    outer = rounded_rect(R + 0.58, R + 0.58, cr + 0.58, 12)
    inner = rounded_rect(R - 0.58, R - 0.58, max(0.1, cr - 0.58), 12)
    ring = poly_prism("PathBedOuter", outer, 0.0, 0.05, m_curb, bevel=0.0)
    hole = poly_prism("PathBedInner", inner, -0.1, 0.2, m_curb, bevel=0.0)
    mod = ring.modifiers.new("Hole", 'BOOLEAN')
    mod.operation = 'DIFFERENCE'
    mod.object = hole
    bpy.context.view_layer.objects.active = ring
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(hole, do_unlink=True)
    finish(ring, m_curb, sharp_angle=math.radians(35))
    for k in range(4):
        n = board["players"][list(board["players"].keys())[k]]["side_normal"]
        nb = (n[0], -n[1])
        cx, cy = nb[0] * (R - 2.0), nb[1] * (R - 2.0)
        hx = 0.58 if abs(nb[0]) < 0.5 else 1.55
        hy = 0.58 if abs(nb[1]) < 0.5 else 1.55
        poly_prism(f"LaneBed{k}", [(cx - hx, cy - hy), (cx + hx, cy - hy), (cx + hx, cy + hy), (cx - hx, cy + hy)], 0.0, 0.05, m_curb)

    # ---- Tiles ----
    for sid, nd in board["nodes"].items():
        shape = nd["shape"]
        kind = shape["kind"]
        px, py = bxy(nd["pos"])
        if kind == "square":
            pts = rounded_rect(half, half, 0.1, 4)
            poly_prism(f"Tile_{sid}", pts, 0.0, TILE_TOP, m_tile, bevel=0.045, origin=(px, py))
        elif kind == "arc":
            c = shape["center"]
            r = float(shape["radius"])
            nn = shape["normal"]
            dd = shape["dir"]
            gap = (1.0 - ts) * 0.5 / r
            t0 = float(shape["theta0"]) + gap
            t1 = float(shape["theta1"]) - gap
            pts = []
            steps = 8
            for rad, rng in ((r + half, range(steps + 1)), (r - half, range(steps, -1, -1))):
                for i in rng:
                    th = t0 + (t1 - t0) * i / steps
                    gx = c[0] + rad * (nn[0] * math.cos(th) + dd[0] * math.sin(th))
                    gz = c[1] + rad * (nn[1] * math.cos(th) + dd[1] * math.sin(th))
                    bx, by = bxy((gx, gz))
                    pts.append((bx - px, by - py))
            poly_prism(f"Tile_{sid}", pts, 0.0, TILE_TOP, m_tile, bevel=0.045, origin=(px, py))
        elif kind == "center":
            poly_prism("Center_48", rounded_rect(1.38, 1.38, 0.42, 8), 0.0, 0.24, m_stone, bevel=0.06)
            poly_prism("CenterTop_48", rounded_rect(1.12, 1.12, 0.32, 8), 0.24, CENTER_TOP, m_dais, bevel=0.05)

    # ---- Home bases (plates + 4 pads); Godot tints per crew / inactive ----
    bsize = float(lay.get("base_plate_size", 2.7)) * 0.5
    for key, pd in board["players"].items():
        bx, by = bxy(pd["base_center"])
        poly_prism(f"Base_{key}", rounded_rect(bsize, bsize, 0.5, 8), 0.0, BASE_TOP, m_base, bevel=0.07, origin=(bx, by))
        pads = []
        for i, s in enumerate(pd["base_slots"]):
            sx, sy = bxy(s)
            pads.append(add_cyl(f"Pad{i}", 0.42, 0.03, (sx, sy, BASE_TOP + 0.005), mat=m_pad, verts=32))
        pobj = join(pads, f"BasePads_{key}")

    # ---- Decor: crates, barrels, coin piles, rocks, bushes on the plateau corners ----
    build_board_decor(H)
    export_glb("board_heist.glb")


def build_board_decor(H):
    m_crate = make_mat("DecorCrate", (0.62, 0.42, 0.24), roughness=0.8)
    m_crate_dark = make_mat("DecorCrateDark", (0.42, 0.28, 0.15), roughness=0.85)
    m_barrel = make_mat("DecorBarrel", (0.56, 0.32, 0.18), roughness=0.75)
    m_iron = make_mat("DecorIron", (0.25, 0.27, 0.32), roughness=0.4, metallic=0.6)
    m_rock = make_mat("DecorRock", (0.5, 0.48, 0.46), roughness=0.95)
    m_bush = make_mat("DecorBush", (0.24, 0.52, 0.22), roughness=0.9)
    m_gold = make_mat("CoinGold", (1.0, 0.74, 0.12), roughness=0.28, metallic=0.75, emission=(1.0, 0.6, 0.05), strength=0.15)
    m_dirt_dark = make_mat("DirtDark", (0.42, 0.30, 0.21), roughness=0.95)
    parts = []
    d = 5.85
    corners = [(d, d), (-d, d), (-d, -d), (d, -d)]
    for ci, (cx, cy) in enumerate(corners):
        sx = 1 if cx > 0 else -1
        sy = 1 if cy > 0 else -1
        parts.append(add_box(f"Crate{ci}", (0.75, 0.75, 0.62), (cx, cy, 0.31), rot=(0, 0, 0.3 * sx * sy), mat=m_crate, bevel=0.05))
        parts.append(add_box(f"CrateBand{ci}", (0.79, 0.79, 0.08), (cx, cy, 0.31), rot=(0, 0, 0.3 * sx * sy), mat=m_crate_dark, bevel=0.02))
        bx, by = cx - sx * 0.2, cy - sy * 0.95
        parts.append(add_cyl(f"Barrel{ci}", 0.3, 0.7, (bx, by, 0.35), mat=m_barrel, verts=20, bevel=0.03))
        for z in (0.12, 0.58):
            parts.append(add_torus(f"Hoop{ci}{z}", 0.305, 0.022, (bx, by, z), mat=m_iron, major_seg=24, minor_seg=6))
        gx, gy = cx - sx * 1.05, cy - sy * 0.05
        for i in range(7):
            a = i * 2.4
            parts.append(add_cyl(f"PileCoin{ci}{i}", 0.09, 0.03, (gx + math.cos(a) * 0.18 * (i % 3) * 0.6, gy + math.sin(a) * 0.15 * (i % 3) * 0.6, 0.02 + 0.03 * (i // 3)), rot=(0.1 * (i % 2), 0, a), mat=m_gold, verts=16))
        parts.append(add_sphere(f"Bush{ci}", 0.36, (cx + sx * 0.55, cy + sy * 0.55, 0.12), scale=(1.2, 1.0, 0.7), mat=m_bush, segs=14, rings=8))
    # scattered stepping stones / rocks on the dirt
    import random
    rnd = random.Random(7)
    R_in = 3.2
    for i in range(26):
        while True:
            x = rnd.uniform(-H + 0.6, H - 0.6)
            y = rnd.uniform(-H + 0.6, H - 0.6)
            ax, ay = abs(x), abs(y)
            on_ring = (4.3 < max(ax, ay) < 5.8)
            on_lane = (min(ax, ay) < 0.7 and max(ax, ay) < 5.8)
            near_base = (max(ax, ay) > 5.6 and min(ax, ay) < 2.6)
            off_board = math.hypot(max(0.0, ax - (H - 5.0)), max(0.0, ay - (H - 5.0))) > 4.6
            near_corner = (ax > 4.4 and ay > 4.4)
            in_center = max(ax, ay) < 1.6
            if not (on_ring or on_lane or near_base or near_corner or in_center or off_board):
                break
        sz = rnd.uniform(0.14, 0.3)
        parts.append(add_cyl(f"Stone{i}", sz, 0.04, (x, y, 0.01), rot=(0, 0, rnd.uniform(0, 3)), scale=(1.0, rnd.uniform(0.6, 1.0), 1.0), mat=m_dirt_dark, verts=7))
    for i in range(10):
        side = rnd.randrange(4)
        t = rnd.uniform(-2.6, 2.6)
        if abs(t) < 2.0:
            t = 2.0 * (1 if t >= 0 else -1) + t * 0.3
        e = H - rnd.uniform(0.3, 0.5)
        x, y = [(t, e), (e, t), (t, -e), (-e, t)][side]
        parts.append(add_sphere(f"Rock{i}", rnd.uniform(0.16, 0.28), (x, y, 0.05), scale=(1.2, 1.0, 0.7), mat=m_rock, segs=8, rings=5))
    join(parts, "Decor")


def build_vault_gate_arch():
    clear_scene()
    m_frame = make_mat("CrewFrame", (0.9, 0.9, 0.95), roughness=0.4, metallic=0.3)
    m_glow = make_mat("CrewGlow", (1.0, 1.0, 1.0), roughness=0.2, emission=(1.0, 1.0, 1.0), strength=2.0)
    m_portal = make_mat("CrewPortal", (1.0, 1.0, 1.0), roughness=0.2, emission=(1.0, 1.0, 1.0), strength=0.6, alpha=0.28)
    m_stone = make_mat("ArchStone", (0.46, 0.48, 0.55), roughness=0.8)
    span = 0.56
    for sx in (-span, span):
        add_box(f"Foot{sx}", (0.26, 0.3, 0.12), (sx, 0, 0.06), mat=m_stone, bevel=0.03)
        add_box(f"Pillar{sx}", (0.16, 0.2, 0.72), (sx, 0, 0.46), mat=m_frame, bevel=0.04)
    bpy.ops.mesh.primitive_torus_add(major_segments=40, minor_segments=14, major_radius=span, minor_radius=0.1,
                                     location=(0, 0, 0.82), rotation=(math.pi / 2, 0, 0))
    arch = bpy.context.active_object
    arch.name = "ArchTop"
    bpy.ops.object.mode_set(mode='EDIT')
    bm = bmesh.from_edit_mesh(arch.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y < -0.02], context='VERTS')  # local y -> world z after rotation
    bmesh.update_edit_mesh(arch.data)
    bpy.ops.object.mode_set(mode='OBJECT')
    finish(arch, m_frame)
    add_torus("GlowRim", span - 0.1, 0.035, (0, 0, 0.82), rot=(math.pi / 2, 0, 0), mat=m_glow, major_seg=40, minor_seg=8)
    add_box("Portal", (span * 2 - 0.2, 0.02, 0.62), (0, 0, 0.47), mat=m_portal, bevel=0.0)
    add_cyl("PortalTop", span - 0.1, 0.02, (0, 0, 0.82), rot=(math.pi / 2, 0, 0), mat=m_portal, verts=32)
    export_glb("vault_gate_arch.glb")


def build_jail_grate():
    clear_scene()
    m_steel = make_mat("GrateSteel", (0.36, 0.4, 0.48), roughness=0.35, metallic=0.7)
    m_dark = make_mat("GrateDark", (0.12, 0.14, 0.18), roughness=0.6)
    s = 1.3
    add_box("Floor", (2.5, 2.5, 0.05), (0, 0, 0.3), mat=m_dark, bevel=0.0)
    for sx in (-s, s):
        add_box(f"FrameX{sx}", (0.16, 2.76, 0.2), (sx, 0, 0.38), mat=m_steel, bevel=0.04)
        add_box(f"FrameY{sx}", (2.76, 0.16, 0.2), (0, sx, 0.38), mat=m_steel, bevel=0.04)
    for i in range(7):
        y = -s + (i + 1) * (2 * s / 8)
        add_cyl(f"Bar{i}", 0.055, 2.6, (0, y, 0.42), rot=(0, math.pi / 2, 0), mat=m_steel, verts=12)
    export_glb("jail_grate.glb")


def build_dice_bevelled():
    clear_scene()
    from mathutils import Vector
    m_ivory = make_mat("DiceIvory", (0.98, 0.96, 0.92), roughness=0.3)
    m_pip = make_mat("DicePip", (0.10, 0.12, 0.18), roughness=0.35)
    m_red = make_mat("DiceRedPip", (0.9, 0.15, 0.18), roughness=0.35)
    add_box("DieBody", (1.0, 1.0, 1.0), (0, 0, 0), mat=m_ivory, bevel=0.17, segments=4)

    def add_pips(normal, u, v, coords, mat):
        for cx, cy in coords:
            pos = normal * 0.49 + u * cx + v * cy
            add_sphere("Pip", 0.085, pos, scale=(1, 1, 1), mat=mat, segs=14, rings=8)

    # Blender +Z -> Godot +Y (face 1), -Z -> Godot -Y (face 6)
    add_pips(Vector((0, 0, 1)), Vector((1, 0, 0)), Vector((0, 1, 0)), [(0, 0)], m_red)
    add_pips(Vector((0, 0, -1)), Vector((1, 0, 0)), Vector((0, 1, 0)), [(-0.24, -0.24), (0.24, -0.24), (-0.24, 0), (0.24, 0), (-0.24, 0.24), (0.24, 0.24)], m_pip)
    add_pips(Vector((0, -1, 0)), Vector((1, 0, 0)), Vector((0, 0, 1)), [(-0.22, -0.22), (0.22, 0.22)], m_pip)
    add_pips(Vector((0, 1, 0)), Vector((1, 0, 0)), Vector((0, 0, 1)), [(-0.22, -0.22), (0.22, -0.22), (0, 0), (-0.22, 0.22), (0.22, 0.22)], m_pip)
    add_pips(Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), [(-0.22, -0.22), (0, 0), (0.22, 0.22)], m_pip)
    add_pips(Vector((-1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)), [(-0.22, -0.22), (0.22, -0.22), (-0.22, 0.22), (0.22, 0.22)], m_pip)
    export_glb("dice_bevelled.glb")


def build_vault_door():
    """Menu hero backdrop: a giant round bank-vault door swung open in its frame."""
    clear_scene()
    m_steel = make_mat("VaultSteel", (0.55, 0.6, 0.68), roughness=0.35, metallic=0.75)
    m_steel_dark = make_mat("VaultSteelDark", (0.3, 0.34, 0.42), roughness=0.4, metallic=0.7)
    m_wall = make_mat("VaultWall", (0.2, 0.24, 0.34), roughness=0.85)
    m_bolt = make_mat("VaultBolt", (0.75, 0.78, 0.82), roughness=0.25, metallic=0.85)
    # Frame (stands in XZ plane, facing -Y)
    add_torus("VaultFrame", 2.1, 0.32, (0, 0, 2.3), rot=(math.pi / 2, 0, 0), mat=m_steel_dark, major_seg=64, minor_seg=16)
    add_torus("VaultFrameInner", 1.82, 0.1, (0, -0.15, 2.3), rot=(math.pi / 2, 0, 0), mat=m_steel, major_seg=64, minor_seg=10)
    # Door, hinged at +X edge of frame and swung open
    door_parts = []
    door_parts.append(add_cyl("DoorDisc", 1.78, 0.5, (0, 0, 0), rot=(math.pi / 2, 0, 0), mat=m_steel, verts=64, bevel=0.06))
    door_parts.append(add_torus("DoorRing", 1.35, 0.08, (0, -0.27, 0), rot=(math.pi / 2, 0, 0), mat=m_steel_dark, major_seg=64, minor_seg=10))
    for i in range(12):
        a = i * math.tau / 12
        door_parts.append(add_cyl(f"Bolt{i}", 0.1, 0.12, (math.cos(a) * 1.58, -0.27, math.sin(a) * 1.58), rot=(math.pi / 2, 0, 0), mat=m_bolt, verts=16))
    door_parts.append(add_torus("Wheel", 0.62, 0.07, (0, -0.42, 0), rot=(math.pi / 2, 0, 0), mat=m_bolt, major_seg=40, minor_seg=10))
    for i in range(3):
        a = i * math.pi / 3
        door_parts.append(add_box(f"Spoke{i}", (1.3, 0.06, 0.08), (0, -0.42, 0), rot=(0, a, 0), mat=m_bolt, bevel=0.02))
    door_parts.append(add_cyl("Hub", 0.18, 0.2, (0, -0.45, 0), rot=(math.pi / 2, 0, 0), mat=m_steel_dark, verts=24))
    door = join(door_parts, "VaultDoor")
    door.location = (2.0, -0.2, 2.3)
    door.rotation_euler = (0, 0, math.radians(-62))
    export_glb("vault_door.glb")


# ----------------------------------------------------------------------------
# Icons
# ----------------------------------------------------------------------------

def render_all_icons():
    for key, rgb in CREWS.items():
        build_thief(key, rgb, has_beard=(key == "red"))
        render_thief_avatar(key, rgb)

    clear_scene()
    c, m_inner = build_coin_parts((0, 0, 0), rot=(math.pi / 2, 0, 0), r=0.3)
    add_cyl("CoinFace", 0.22, 0.1, (0, -0.0, 0), rot=(math.pi / 2, 0, 0), mat=m_inner, verts=32)
    m_star = make_mat("CoinStar", (1.0, 0.9, 0.4), roughness=0.3, metallic=0.5)
    add_cone("Star", 0.12, 0.0, 0.04, (0, -0.06, 0), rot=(math.pi / 2, 0, 0), mat=m_star, verts=5)
    render_icon("icon_coin.png", elev=4, azim=-14)

    build_gem_icon()
    render_icon("icon_gem.png", elev=24, azim=-20)

    build_gold_bag()
    render_icon("icon_gold_bag.png")
    build_diamond_chest()
    render_icon("icon_diamond_chest.png")
    build_royal_treasure_chest()
    render_icon("icon_royal_treasure.png")
    build_blaster()
    render_icon("icon_blaster.png", elev=18, azim=-10)
    build_dynamite_bundle()
    render_icon("icon_dynamite.png", elev=26, azim=-18)
    build_smoke_bomb()
    render_icon("icon_smoke_bomb.png", elev=14, azim=-20)
    build_shield_emitter()
    render_icon("icon_shield.png", elev=10, azim=-12)
    build_gadget_crate()
    render_icon("icon_gadget_crate.png")


def build_all_models():
    for key, rgb in CREWS.items():
        build_thief(key, rgb, has_beard=(key == "red"))
    build_coin()
    build_gold_bag()
    build_diamond_chest()
    build_royal_treasure_chest()
    build_gadget_crate()
    build_dynamite_bundle()
    build_blaster()
    build_smoke_bomb()
    build_shield_emitter()
    build_vault_gate_arch()
    build_jail_grate()
    build_dice_bevelled()
    build_vault_door()
    build_board()


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    do_models = "--models" in argv or not argv
    do_icons = "--icons" in argv or not argv
    only = [a.split("=", 1)[1] for a in argv if a.startswith("--only=")]
    if only:
        for fn in only[0].split(","):
            globals()[fn]()
        return
    if do_models:
        build_all_models()
        print("=== MODELS DONE ===")
    if do_icons:
        render_all_icons()
        print("=== ICONS DONE ===")


if __name__ == "__main__":
    main()
