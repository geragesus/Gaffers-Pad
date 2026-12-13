import bpy, math, os, json
from mathutils import Vector

OUT_DIR = r"F:\GaffersPad\landing-handoff"
GLB = os.path.join(OUT_DIR, "gaffer-logo2.glb")
summary = json.load(open(os.path.join(OUT_DIR, "logo_parts", "summary.json"), encoding="utf-8"))
HINGE = summary["_hinge"]

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = 'BLENDER_EEVEE_NEXT'
scene.render.resolution_x = 800; scene.render.resolution_y = 600
scene.render.film_transparent = False
world = bpy.data.worlds.new("World"); scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs[0].default_value = (0.008, 0.008, 0.012, 1.0)

def srgb(c):
    return tuple(pow(v/255.0, 2.2) for v in c)

def mat(name, rgb, metallic, roughness, emission=None, estr=0.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*srgb(rgb), 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*srgb(emission), 1.0)
        bsdf.inputs["Emission Strength"].default_value = estr
    return m

GOLD = mat("Gold", (242,156,31), 0.9, 0.3)
LENS_M = mat("LensMat", (255,217,163), 0.25, 0.3, emission=(255,190,110), estr=1.2)

# beam gradient texture material
def beam_material():
    img = bpy.data.images.new("BeamGradient", 256, 16, alpha=True)
    px = []
    for y in range(16):
        for x in range(256):
            u = x/255.0
            a = pow(1.0-u, 1.6) * 0.85
            px += [242/255.0, 156/255.0, 31/255.0, a]
    img.pixels = px
    m = bpy.data.materials.new("BeamMat"); m.use_nodes = True
    m.blend_method = 'BLEND'
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = 0.6
    tex = m.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = img
    m.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    m.node_tree.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    return m

BEAM_M = beam_material()
MATS = {"Body": GOLD, "SlatTop": GOLD, "LetterG": GOLD, "Lens": LENS_M, "Beam": BEAM_M}
BEVEL = {"Body": 0.008, "LetterG": 0.008, "SlatTop": 0.006}

objects = {}
for name in ("Body", "SlatTop", "LetterG", "Lens", "Beam"):
    path = os.path.join(OUT_DIR, "logo_parts", f"part_{name}.obj")
    before = set(scene.objects)
    bpy.ops.wm.obj_import(filepath=path, forward_axis='Y', up_axis='Z')
    new = [o for o in scene.objects if o not in before and o.type == 'MESH']
    ob = new[0]
    ob.name = name
    if ob.data.materials: ob.data.materials[0] = MATS[name]
    else: ob.data.materials.append(MATS[name])
    # consistent normals
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode='OBJECT')
    if name in BEVEL:
        mod = ob.modifiers.new("bev", 'BEVEL')
        mod.width = BEVEL[name]; mod.segments = 2
        bpy.ops.object.modifier_apply(modifier=mod.name)
    ob.select_set(False)
    objects[name] = ob

# proud offsets (front is -Y in Blender)
objects["SlatTop"].location.y -= 0.015
objects["LetterG"].location.y -= 0.02
objects["Lens"].location.y -= 0.20

# hinge origin for the slat
slat = objects["SlatTop"]
scene.cursor.location = (HINGE[0], 0, HINGE[1])
bpy.context.view_layer.objects.active = slat
slat.select_set(True)
bpy.ops.object.origin_set(type='ORIGIN_CURSOR', center='MEDIAN')
slat.select_set(False)

# lights + cameras
def add_light(name, loc, energy, size=4.0):
    data = bpy.data.lights.new(name, 'AREA'); data.energy = energy; data.shape = 'DISK'; data.size = size
    o = bpy.data.objects.new(name, data); scene.collection.objects.link(o); o.location = loc
    d = Vector((0, 0, 0.2)) - o.location
    o.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
add_light("Key", (3.0, -4.5, 3.0), 900)
add_light("Fill", (-4.0, -3.0, 0.5), 350)
add_light("Top", (0, -1.0, 5.0), 500)
cam_data = bpy.data.cameras.new("Cam"); cam_data.lens = 40
cam = bpy.data.objects.new("Cam", cam_data); scene.collection.objects.link(cam); scene.camera = cam
def look_at(obj, target):
    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
views = {"logo2-front": (0, -6.6, 0.3), "logo2-threequarter": (3.9, -5.0, 2.1), "logo2-side": (6.6, -0.4, 0.3)}
for nm, loc in views.items():
    cam.location = loc; look_at(cam, (0.2, 0, 0.1))
    scene.render.filepath = os.path.join(OUT_DIR, nm + ".png")
    bpy.ops.render.render(write_still=True)

bpy.ops.object.select_all(action='DESELECT')
for ob in objects.values(): ob.select_set(True)
bpy.context.view_layer.objects.active = objects["Body"]
bpy.ops.export_scene.gltf(filepath=GLB, export_format='GLB', export_apply=True, export_yup=True)
print("EXPORTED", GLB, os.path.getsize(GLB))
tot = 0
for ob in objects.values():
    tris = sum(len(p.vertices)-2 for p in ob.data.polygons); tot += tris
    print("OBJ", ob.name, "tris", tris)
print("TOTAL TRIS", tot)
