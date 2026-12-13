import bpy, math, os, json
from mathutils import Vector

OUT_DIR = r"F:\GaffersPad\landing-handoff"
GLB = os.path.join(OUT_DIR, "gaffer-logo-extruded.glb")
DATA = json.load(open(os.path.join(OUT_DIR, "logo_contours.json"), encoding="utf-8"))
IMG = DATA["image"]; BX = DATA["bbox"]
SCALE = 3.1 / max(1, (BX[2] - BX[0]))   # logo width -> 3.1 units
CX = (BX[0] + BX[2]) / 2.0; CY = (BX[1] + BX[3]) / 2.0

def to_local(px, py):
    return ((px - CX) * SCALE, (CY - py) * SCALE)  # (x, z-up)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = 'BLENDER_EEVEE_NEXT'
scene.render.resolution_x = 800; scene.render.resolution_y = 600
world = bpy.data.worlds.new("World"); scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs[0].default_value = (0.008, 0.008, 0.01, 1.0)

def mat_from_rgb(name, rgb, metallic, roughness, emission=None):
    m = bpy.data.materials.new(name); m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    lin = [pow(c / 255.0, 2.2) for c in rgb]
    bsdf.inputs["Base Color"].default_value = (*lin, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*[pow(c/255.0,2.2) for c in emission], 1.0)
        bsdf.inputs["Emission Strength"].default_value = 1.6
    return m

EXTRUDE = {"Body": 0.10, "SlatTop": 0.09, "LetterG": 0.16, "Cone": 0.13, "Lens": 0.18}
objects = {}
for part in DATA["parts"]:
    name = part["name"]
    rgb = part["mean_rgb"]
    is_gold = (rgb[0] > 150 and rgb[1] > 90 and rgb[2] < 170)
    m = mat_from_rgb(name + "Mat", rgb, 0.9 if is_gold else 0.4, 0.32 if is_gold else 0.45,
                     emission=(255, 190, 110) if name == "Lens" else None)
    cu = bpy.data.curves.new(name, 'CURVE')
    cu.dimensions = '3D'
    cu.extrude = EXTRUDE.get(name, 0.1)
    cu.bevel_depth = 0.012
    cu.bevel_resolution = 2
    cu.fill_mode = 'FULL'
    ob = bpy.data.objects.new(name, cu)
    scene.collection.objects.link(ob)
    # curve in XY plane: x = model x, y = model z(up); object rotated X 90 later
    for poly_pts in part["outers"]:
        sp = cu.splines.new('POLY')
        sp.points.add(len(poly_pts) - 1)
        for i, (px, py) in enumerate(poly_pts):
            lx, lz = to_local(px, py)
            sp.points[i].co = (lx, lz, 0, 1)
        sp.use_cyclic_u = True
    for hole_pts in part.get("holes", []):
        if len(hole_pts) < 3: continue
        sp = cu.splines.new('POLY')
        sp.points.add(len(hole_pts) - 1)
        for i, (px, py) in enumerate(hole_pts):
            lx, lz = to_local(px, py)
            sp.points[i].co = (lx, lz, 0, 1)
        sp.use_cyclic_u = True
    cu.materials.append(m)
    # bake orientation: local XY -> world XZ (front faces -Y)
    ob.rotation_euler = (math.radians(90), 0, 0)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    bpy.ops.object.convert(target='MESH')
    ob = bpy.context.active_object
    ob.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    ob.select_set(False)
    objects[name] = ob

# LetterG stands proud of the frame front
if "LetterG" in objects:
    objects["LetterG"].location.y -= 0.05
if "Lens" in objects:
    objects["Lens"].location.y -= 0.03

# slat hinge: origin at left end of the slat (in model coords from contour bbox of SlatTop part)
slat = objects.get("SlatTop")
if slat:
    # hinge point: image px approx (262, 560) -> local model coords
    hx, hz = to_local(BX[0] + 6, 560)
    scene.cursor.location = (hx, 0, hz)
    bpy.context.view_layer.objects.active = slat
    slat.select_set(True)
    bpy.ops.object.origin_set(type='ORIGIN_CURSOR', center='MEDIAN')
    slat.select_set(False)
    # slat tilt is already in the traced contour; three.js animates node rotation.z around this hinge origin

# lights + cameras (renders only; excluded from export by selection below)
def add_light(name, loc, energy, size=4.0):
    data = bpy.data.lights.new(name, 'AREA'); data.energy = energy; data.shape = 'DISK'; data.size = size
    o = bpy.data.objects.new(name, data); scene.collection.objects.link(o); o.location = loc
    d = Vector((0, 0, 0.2)) - o.location
    o.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
add_light("Key", (3.0, -4.5, 3.0), 900)
add_light("Fill", (-4.0, -3.0, 0.5), 350)
add_light("Top", (0, -1.0, 5.0), 500)
cam_data = bpy.data.cameras.new("Cam"); cam_data.lens = 42
cam = bpy.data.objects.new("Cam", cam_data); scene.collection.objects.link(cam); scene.camera = cam
def look_at(obj, target):
    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
views = {"logoext-front": (0, -6.4, 0.35), "logoext-threequarter": (3.8, -4.8, 2.1), "logoext-side": (6.4, -0.4, 0.35)}
for nm, loc in views.items():
    cam.location = loc; look_at(cam, (0, 0, 0.15))
    scene.render.filepath = os.path.join(OUT_DIR, nm + ".png")
    bpy.ops.render.render(write_still=True)

bpy.ops.object.select_all(action='DESELECT')
for ob in objects.values():
    ob.select_set(True)
bpy.context.view_layer.objects.active = objects["Body"]
bpy.ops.export_scene.gltf(filepath=GLB, export_format='GLB', export_apply=True, export_yup=True)
print("EXPORTED", GLB, os.path.getsize(GLB))
tot = 0
for ob in objects.values():
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    tot += tris
    print("OBJ", ob.name, "tris", tris)
print("TOTAL TRIS", tot)
