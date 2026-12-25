"""Blender EEVEE hero/still renders for the Kiepie Quad battle trailer.

Uses the real Godot GLB vehicle models (no new geometry). Renders one dark-studio
hero plate per vehicle plus a five-rider lineup wide shot.

Run:
  blender -b -noaudio --python-exit-code 7 -P src/render_trailer_cutins.py -- \
      --out "$HOME/kiepie-highlights-build/cinematic" --width 1280 --height 720
"""

import math
import os
import sys
import time

import bpy
from mathutils import Vector


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    opts = {"out": os.path.expanduser("~/kiepie-highlights-build/cinematic"),
            "width": "1280", "height": "720", "only": ""}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--out":
            opts["out"] = argv[i + 1]; i += 2
        elif a == "--width":
            opts["width"] = argv[i + 1]; i += 2
        elif a == "--height":
            opts["height"] = argv[i + 1]; i += 2
        elif a == "--only":
            opts["only"] = argv[i + 1]; i += 2
        else:
            i += 1
    return opts


REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(REPO, "godot", "assets")

VEHICLES = [
    ("kiepie_quad", "Kiepie_Bike.glb"),
    ("nardus", "Pogo_Nardus.glb"),
    ("bigben", "Aston_Martin.glb"),
    ("evan", "Evan_Skeleton.glb"),
    ("lea", "Lea_Unicorn.glb"),
]


def clear_scene():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.lights, bpy.data.cameras):
        for item in list(block):
            if item.users == 0:
                block.remove(item)


def setup_world():
    sc = bpy.context.scene
    world = bpy.data.worlds.get("TrailerWorld") or bpy.data.worlds.new("TrailerWorld")
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value = (0.008, 0.011, 0.020, 1.0)
        bg.inputs[1].default_value = 1.0
    sc.world = world


def import_glb(fname):
    before = set(o.name for o in bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ASSETS, fname))
    bpy.context.view_layer.update()
    new_objs = [o for o in bpy.context.scene.objects if o.name not in before]
    return new_objs


def bounds(objs):
    mn = Vector((1e9, 1e9, 1e9))
    mx = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        if o.type != 'MESH':
            continue
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            for i in range(3):
                mn[i] = min(mn[i], w[i])
                mx[i] = max(mx[i], w[i])
    return mn, mx


def add_area(name, loc, target, energy, color, size):
    data = bpy.data.lights.new(name, 'AREA')
    data.energy = energy
    data.color = color
    data.size = size
    ob = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = loc
    ob.rotation_euler = ((Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler())
    return ob


def add_floor(z, size=40.0):
    mesh = bpy.data.meshes.new("Floor")
    s = size * 0.5
    mesh.from_pydata([(-s, -s, 0), (s, -s, 0), (s, s, 0), (-s, s, 0)], [], [(0, 1, 2, 3)])
    mesh.update()
    ob = bpy.data.objects.new("Floor", mesh)
    ob.location = (0, 0, z - 0.002)
    mat = bpy.data.materials.get("FloorMat") or bpy.data.materials.new("FloorMat")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.013, 0.016, 0.024, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.42
        bsdf.inputs["Metallic"].default_value = 0.55
    mesh.materials.append(mat)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def setup_render(width, height, out_path):
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.resolution_x = width
    sc.render.resolution_y = height
    sc.render.resolution_percentage = 100
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGB'
    sc.render.film_transparent = False
    sc.render.filepath = out_path
    if hasattr(sc, "eevee") and hasattr(sc.eevee, "taa_render_samples"):
        sc.eevee.taa_render_samples = 32
    sc.view_settings.look = 'AgX - Medium High Contrast'


def render(path):
    t = time.time()
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("RENDER", os.path.basename(path), "sec", round(time.time() - t, 1))


def hero_plate(asset_name, fname, out_dir, width, height):
    clear_scene()
    setup_world()
    objs = import_glb(fname)
    mn, mx = bounds(objs)
    center = (mn + mx) * 0.5
    size = max((mx - mn).x, (mx - mn).y, (mx - mn).z)
    add_floor(mn.z, size=size * 14.0)

    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = 50.0
    cam = bpy.data.objects.new("Cam", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    ext = mx - mn
    aspect = float(width) / float(height)
    h_half = 18.0 / 50.0
    v_half = h_half / aspect
    need = max(ext.x * 0.5 / h_half, ext.z * 0.5 / v_half, ext.y * 0.5 / h_half) * 1.22
    look = Vector((center.x, center.y, mn.z + ext.z * 0.48))
    cam.location = look + Vector((0.58, -0.76, 0.42)).normalized() * need
    cam.rotation_euler = (look - cam.location).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.scene.camera = cam
    print("FRAME", asset_name, "ext", tuple(round(v, 2) for v in ext), "dist", round(need, 2))

    # warm key, cyan rim, soft fill
    add_area("Key", (center.x + size * 1.4, center.y - size * 1.6, center.z + size * 1.9),
             center, 900.0 * (size / 1.5) ** 2, (1.0, 0.74, 0.46), size * 2.4)
    add_area("Rim", (center.x - size * 1.6, center.y + size * 1.7, center.z + size * 1.1),
             center, 1400.0 * (size / 1.5) ** 2, (0.30, 0.78, 1.0), size * 1.6)
    add_area("Fill", (center.x - size * 1.2, center.y - size * 1.4, center.z + size * 0.5),
             center, 260.0 * (size / 1.5) ** 2, (0.55, 0.62, 0.85), size * 2.0)

    setup_render(width, height, os.path.join(out_dir, asset_name + ".png"))
    render(os.path.join(out_dir, asset_name + ".png"))


def lineup_plate(out_dir, width, height):
    clear_scene()
    setup_world()
    slots = []
    for name, fname in VEHICLES:
        objs = import_glb(fname)
        slots.append((name, objs))
    # Arrange in a shallow arc along X by each GLB's own centre (roots may be transformed).
    positions = [(-4.4, 0.0), (-2.2, 0.9), (0.0, 1.3), (2.2, 0.9), (4.4, 0.0)]
    for i, (name, objs) in enumerate(slots):
        gmn, gmx = bounds(objs)
        gcx = (gmn.x + gmx.x) * 0.5
        gcy = (gmn.y + gmx.y) * 0.5
        tx, ty = positions[i]
        for o in objs:
            if o.parent is None:
                o.location.x += tx - gcx
                o.location.y += ty - gcy
    bpy.context.view_layer.update()
    # recompute overall bounds
    all_objs = [o for _, objs in slots for o in objs]
    mn, mx = bounds(all_objs)
    center = (mn + mx) * 0.5
    size = max((mx - mn).x, (mx - mn).y, (mx - mn).z)
    add_floor(mn.z, size=size * 8.0)

    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = 35.0
    cam = bpy.data.objects.new("Cam", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    ext = mx - mn
    aspect = float(width) / float(height)
    h_half = 18.0 / 35.0
    v_half = h_half / aspect
    need = max(ext.x * 0.5 / h_half, ext.z * 0.5 / v_half) * 1.18
    look = Vector((center.x, center.y, mn.z + ext.z * 0.56))
    cam.location = look + Vector((0.0, -1.0, 0.14)).normalized() * need
    cam.rotation_euler = (look - cam.location).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.scene.camera = cam
    print("FRAME lineup ext", tuple(round(v, 2) for v in ext), "dist", round(need, 2))

    add_area("Key", (center.x + 2.0, center.y - size * 1.2, center.z + size * 1.5),
             center, 2400.0, (1.0, 0.78, 0.52), size * 1.5)
    add_area("RimL", (center.x - size * 0.9, center.y + size * 0.8, center.z + size * 0.8),
             center, 3200.0, (0.30, 0.78, 1.0), size * 1.3)
    add_area("RimR", (center.x + size * 0.9, center.y + size * 0.8, center.z + size * 0.8),
             center, 2400.0, (1.0, 0.62, 0.34), size * 1.3)
    add_area("Front", (center.x, center.y - size * 1.1, center.z + size * 0.7),
             center, 1800.0, (0.86, 0.9, 1.0), size * 1.6)

    setup_render(width, height, os.path.join(out_dir, "lineup.png"))
    render(os.path.join(out_dir, "lineup.png"))


def main():
    opts = parse_args()
    os.makedirs(opts["out"], exist_ok=True)
    width = int(opts["width"]); height = int(opts["height"])
    only = opts["only"]
    if only in ("", "lineup"):
        lineup_plate(opts["out"], width, height)
    if only not in ("", "lineup"):
        for name, fname in VEHICLES:
            if only and only != name:
                continue
            hero_plate(name, fname, opts["out"], width, height)
    elif only == "":
        for name, fname in VEHICLES:
            hero_plate(name, fname, opts["out"], width, height)
    print("DONE")


main()
