import bpy, math, os
from mathutils import Vector

OUT_DIR = r"F:\GaffersPad\landing-handoff"
GLB = os.path.join(OUT_DIR, "gaffer-logo.glb")

# --- clean scene ---
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = 'BLENDER_EEVEE_NEXT'
scene.render.resolution_x = 800
scene.render.resolution_y = 600
scene.render.film_transparent = False
world = bpy.data.worlds.new("World")
scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs[0].default_value = (0.008, 0.008, 0.01, 1.0)
bg.inputs[1].default_value = 1.0

def mat(name, color, metallic, roughness, emission=None, estr=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = estr
    return m

DARK = mat("DarkMetal", (0.02, 0.02, 0.025), 0.85, 0.36)
GOLD = mat("Gold", (0.85, 0.55, 0.16), 1.0, 0.28)
BLACK = mat("StripeBlack", (0.01, 0.01, 0.012), 0.4, 0.5)
LENS = mat("Lens", (1.0, 0.82, 0.55), 0.2, 0.25, emission=(1.0, 0.72, 0.35), estr=2.2)

def finish(obj, bevel=0.0, smooth=False):
    if bevel > 0:
        mod = obj.modifiers.new("bev", 'BEVEL')
        mod.width = bevel
        mod.segments = 3
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    if smooth:
        for p in obj.data.polygons:
            p.use_smooth = True
    return obj

def box(name, dims, loc, material, bevel=0.0, rot=(0,0,0)):
    bpy.ops.mesh.primitive_cube_add(location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.dimensions = dims
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if material: o.data.materials.append(material)
    return finish(o, bevel)

# --- Body ---
body = box("Body", (2.3, 0.22, 1.45), (0, 0, 0), DARK, bevel=0.045)

# gold front trim (thin frame on the face)
trim_t = 0.055
box("TrimTop",    (2.16, 0.03, trim_t), (0, -0.115,  0.66), GOLD)
box("TrimBottom", (2.16, 0.03, trim_t), (0, -0.115, -0.66), GOLD)
box("TrimLeft",   (trim_t, 0.03, 1.32), (-1.05, -0.115, 0), GOLD)
box("TrimRight",  (trim_t, 0.03, 1.32), ( 1.05, -0.115, 0), GOLD)

# --- SlatTop on a hinge pivot (left end), tilted open ---
pivot = bpy.data.objects.new("SlatPivot", None)
scene.collection.objects.link(pivot)
pivot.location = (-1.15, 0, 0.93)

slat = box("SlatTop", (2.3, 0.18, 0.34), (0, 0, 0.93), GOLD, bevel=0.03)
slat.parent = pivot
slat.matrix_parent_inverse = pivot.matrix_world.inverted()
# stripes on the front face of the slat (children of slat local space via world placement before parenting)
stripes = []
for i in range(6):
    sx = -0.92 + i * 0.37
    # place in world at slat front, then parent keeping transform
    s = box(f"Stripe{i}", (0.16, 0.02, 0.4), (sx, -0.105, 0.93), BLACK, rot=(0, math.radians(38), 0))
    stripes.append(s)
for s in stripes:
    s.parent = pivot
    s.matrix_parent_inverse = pivot.matrix_world.inverted()

pivot.rotation_euler = (0, math.radians(-13), 0)

# hinge knuckle
bpy.ops.mesh.primitive_cylinder_add(radius=0.055, depth=0.3, location=(-1.15, 0, 0.93), rotation=(math.radians(90), 0, 0))
knuckle = bpy.context.active_object
knuckle.name = "Hinge"
knuckle.data.materials.append(GOLD)

# --- Letter G (extruded text) ---
bpy.ops.object.text_add(location=(-0.32, -0.1, 0.0), rotation=(math.radians(90), 0, 0))
g = bpy.context.active_object
g.name = "LetterG"
g.data.body = "G"
g.data.align_x = 'CENTER'
g.data.align_y = 'CENTER'
g.data.size = 1.05
g.data.extrude = 0.09
g.data.bevel_depth = 0.015
g.data.bevel_resolution = 3
g.data.materials.append(GOLD)
bpy.context.view_layer.objects.active = g
g.select_set(True)
bpy.ops.object.convert(target='MESH')
g = bpy.context.active_object
g.name = "LetterG"

# --- Projector cone + lens on the right side ---
bpy.ops.mesh.primitive_cone_add(vertices=28, radius1=0.34, radius2=0.06, depth=0.72,
                                location=(1.48, 0, 0), rotation=(0, math.radians(90), 0))
cone = bpy.context.active_object
cone.name = "Cone"
cone.data.materials.append(GOLD)
finish(cone, bevel=0.0, smooth=True)

bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.13, depth=0.07,
                                    location=(1.85, 0, 0), rotation=(0, math.radians(90), 0))
lens = bpy.context.active_object
lens.name = "Lens"
lens.data.materials.append(LENS)
finish(lens, smooth=True)

# decimate heavy text a bit
for ob in (g, cone):
    mod = ob.modifiers.new("dec", 'DECIMATE')
    mod.ratio = 0.6
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=mod.name)

# --- lights + cameras for renders ---
def add_light(name, loc, energy, size=4.0):
    data = bpy.data.lights.new(name, 'AREA')
    data.energy = energy
    data.shape = 'DISK'
    data.size = size
    o = bpy.data.objects.new(name, data)
    scene.collection.objects.link(o)
    o.location = loc
    # point at origin
    direction = Vector((0, 0, 0.3)) - o.location
    o.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
    return o

add_light("Key", (3.0, -4.5, 3.0), 900)
add_light("Fill", (-4.0, -3.0, 0.5), 350)
add_light("Top", (0, -1.0, 5.0), 500)

cam_data = bpy.data.cameras.new("Cam")
cam = bpy.data.objects.new("Cam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
cam_data.lens = 42

def look_at(obj, target):
    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()

views = {
    "logo-front": (0, -6.2, 0.35),
    "logo-threequarter": (3.6, -4.6, 2.0),
    "logo-side": (6.2, -0.4, 0.35),
}
for name, loc in views.items():
    cam.location = loc
    look_at(cam, (0.15, 0, 0.25))
    scene.render.filepath = os.path.join(OUT_DIR, name + ".png")
    bpy.ops.render.render(write_still=True)

# --- export GLB ---
bpy.ops.object.select_all(action='DESELECT')
for ob in scene.objects:
    if ob.type in ('MESH', 'FONT'):
        ob.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.export_scene.gltf(filepath=GLB, export_format='GLB', export_apply=True, export_yup=True)
print("EXPORTED", GLB, os.path.getsize(GLB))
for ob in scene.objects:
    if ob.type == 'MESH':
        print("OBJ", ob.name, "tris", sum(len(p.vertices)-2 for p in ob.data.polygons))
