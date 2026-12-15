"""Фаза B (PROMPT_RIG_BUILDER): конвертация rigged/*.blend из пака в GLB.

Запуск: blender --background --python tools/convert_blend_to_glb.py -- <in.blend> <out.glb>
Печатает JSON-отчёт: треугольники (оценённые модификаторы), world bbox в мм, объекты.
Экспорт: GLB, метры, Y-вверх (стандарт glTF), модификаторы применены, скины не нужны
(ползунки рига в приложении двигают узлы, а не кости Blender).
"""

import json
import sys

import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1 :]
blend_path, glb_path = argv[0], argv[1]
target_triangles = int(argv[2]) if len(argv) > 2 else 8000

bpy.ops.wm.open_mainfile(filepath=blend_path)

depsgraph = bpy.context.evaluated_depsgraph_get()
triangles = 0
min_v = Vector((float("inf"),) * 3)
max_v = Vector((float("-inf"),) * 3)
object_names = []

for obj in bpy.data.objects:
    object_names.append(obj.name)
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

# Децимация под бюджет (пропорционально по объектам), затем экспорт.
# ВАЖНО: мелкие детали (винты, ручки) не доводим до вырождения: если после
# децимации остаётся <24 треугольников — объект не трогаем (диагностика
# 2026-12-15: поголовная децимация ломала рендер WebView2).
if triangles > target_triangles:
    ratio = target_triangles / triangles
    for obj in list(bpy.data.objects):
        if obj.type != "MESH":
            continue
        mesh = obj.data
        mesh.calc_loop_triangles()
        if len(mesh.loop_triangles) * ratio < 24:
            continue
        mod = obj.modifiers.new(name="decimate", type="DECIMATE")
        mod.ratio = ratio
        bpy.context.view_layer.objects.active = obj
        try:
            bpy.ops.object.modifier_apply(modifier=mod.name)
        except Exception:
            obj.modifiers.remove(mod)

bpy.ops.export_scene.gltf(
    filepath=glb_path,
    export_format="GLB",
    export_apply=True,
    export_skins=False,
    export_morph=False,
    export_yup=True,
)

print(
    "CONVERT_REPORT "
    + json.dumps(
        {
            "blend": blend_path,
            "glb": glb_path,
            "triangles": triangles,
            "bbox_mm": size_mm,
            "objects": object_names,
        },
        ensure_ascii=False,
    )
)
