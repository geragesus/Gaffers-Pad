"""Запасной путь Фазы B: STL из models/ пака → GLB (Blender 4.2 не открывает
rigged/*.blend от Blender 5.3). Статика без иерархии узлов — только проверка
геометрии/габаритов; основной путь — convert_blend_to_glb.py на Blender 5.x.

Запуск: blender --background --python tools/convert_stl_to_glb.py -- <in.stl> <out.glb>
"""

import json
import sys

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1 :]
stl_path, glb_path = argv[0], argv[1]
target_triangles = int(argv[2]) if len(argv) > 2 else 8000

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.stl_import(filepath=stl_path)

# STL пака — в миллиметрах: масштаб в метры и применение трансформации.
for obj in bpy.data.objects:
    if obj.type == "MESH":
        obj.scale = (0.001, 0.001, 0.001)
bpy.ops.object.select_all(action="SELECT")
bpy.context.view_layer.objects.active = bpy.data.objects[0]
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

# Децимация под бюджет Фазы B (приборы ≤8000 треугольников).
for obj in list(bpy.data.objects):
    if obj.type != "MESH":
        continue
    mesh = obj.data
    mesh.calc_loop_triangles()
    count = len(mesh.loop_triangles)
    if count > target_triangles:
        mod = obj.modifiers.new(name="decimate", type="DECIMATE")
        mod.ratio = target_triangles / count
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)

depsgraph = bpy.context.evaluated_depsgraph_get()
triangles = 0
min_v = Vector((float("inf"),) * 3)
max_v = Vector((float("-inf"),) * 3)
for obj in bpy.data.objects:
    if obj.type != "MESH":
        continue
    evaluated = obj.evaluated_get(depsgraph)
    mesh = evaluated.to_mesh()
    mesh.calc_loop_triangles()
    triangles += len(mesh.loop_triangles)
    for corner in evaluated.bound_box:
        world = evaluated.matrix_world @ Vector(corner)
        for i in range(3):
            min_v[i] = min(min_v[i], world[i])
            max_v[i] = max(max_v[i], world[i])
    evaluated.to_mesh_clear()

size_mm = [round((max_v[i] - min_v[i]) * 1000.0, 1) for i in range(3)]

bpy.ops.export_scene.gltf(
    filepath=glb_path,
    export_format="GLB",
    export_apply=True,
    export_yup=True,
)

print(
    "CONVERT_REPORT "
    + json.dumps(
        {"stl": stl_path, "glb": glb_path, "triangles": triangles, "bbox_mm": size_mm},
        ensure_ascii=False,
    )
)
