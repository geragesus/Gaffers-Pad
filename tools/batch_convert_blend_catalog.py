"""Фаза B/C: ПОЛНЫЙ батч rigged/*.blend -> GLB (Blender 5.x) + манифесты всех 184.

Категории каталога — из SPECS.type; бюджеты треугольников по отчёту пака.
Существующие GLB подвыборки не пересоздаются (только манифесты дополняются),
новые конвертируются последовательно. Манифесты: rigProps/rigBones из rig.json.
Запуск: python tools/batch_convert_blend_catalog.py [blender.exe]
"""

import json
import os
import shutil
import subprocess
import sys

BLENDER = sys.argv[1] if len(sys.argv) > 1 else r"C:\Program Files\Blender Foundation\Blender 4.2\blender.exe"
PACK = r"F:\Gesus Studio\3d models gafferspad"
REPO = r"F:\GaffersPad-windows"
CONVERTER = os.path.join(REPO, "tools", "convert_blend_to_glb.py")
GLB_OUT = os.path.join(REPO, "assets", "web3d", "models", "catalog")
CATALOG_OUT = os.path.join(REPO, "assets", "catalog")
PREVIEW_OUT = os.path.join(CATALOG_OUT, "previews")

# SPECS.type -> (категория каталога, бюджет треугольников)
TYPE_MAP = {
    "stand": ("stands", 6000),
    "mount": ("stands", 4000),
    "fixture": ("fixtures", 8000),
    "modifier": ("modifiers", 3000),
    "grip": ("modifiers", 3000),
    "truss": ("truss", 8000),
    "truss_grip": ("truss", 3000),
    "camera": ("cameras", 8000),
    "lens": ("cameras", 4000),
    "stabilizer": ("cameras", 4000),
    "camera_support": ("cameras", 4000),
    "actor": ("actors", 12000),
    "actor_base": ("actors", 12000),
    "fabric": ("fabrics", 1200),
    "grip_frame": ("fabrics", 3000),
}
WARDROBE_TYPES = {"wardrobe_bottom", "wardrobe_footwear", "wardrobe_headwear", "wardrobe_top"}


def category_for(spec_type: str | None) -> tuple[str, int]:
    if spec_type in WARDROBE_TYPES:
        return "wardrobe", 6000
    return TYPE_MAP.get(spec_type or "", ("fixtures", 6000))


def main() -> int:
    os.makedirs(GLB_OUT, exist_ok=True)
    os.makedirs(PREVIEW_OUT, exist_ok=True)
    with open(os.path.join(PACK, "SPECS.json"), encoding="utf-8") as f:
        specs = json.load(f)
    with open(os.path.join(PACK, "rig.json"), encoding="utf-8") as f:
        rig = json.load(f)

    stems = sorted(
        fn[:-6] for fn in os.listdir(os.path.join(PACK, "rigged")) if fn.endswith(".blend")
    )
    ok, fail = [], []
    for stem in stems:
        spec = specs.get(stem) or {}
        category, target = category_for(spec.get("type"))
        glb = os.path.join(GLB_OUT, f"{stem}.glb")
        blend = os.path.join(PACK, "rigged", f"{stem}.blend")
        # Возобновляемость: уже сконвертированные в этом прогоне пропускаем
        # (manifest.sourceNote помечается в конце обработки каждой модели).
        _mpath = os.path.join(CATALOG_OUT, f"{stem}.json")
        _done = os.path.exists(glb) and os.path.exists(_mpath) and "rigged blend" in open(_mpath, encoding="utf-8").read()
        if not _done:
            r = subprocess.run(
                [BLENDER, "--background", "--python", CONVERTER, "--", blend, glb, str(target)],
                capture_output=True,
                text=True,
            )
            report = next(
                (ln for ln in (r.stdout or "").splitlines() if "CONVERT_REPORT" in ln), None
            )
            if not report:
                print(f"FAIL {stem}\n{(r.stderr or '')[-500:]}", flush=True)
                fail.append(stem)
                continue
            data = json.loads(report.split("CONVERT_REPORT ", 1)[1])
            print(f"OK {stem} tris={data['triangles']}", flush=True)
        else:
            data = {"objects": []}
            print(f"SKIP {stem} (exists)", flush=True)
        ok.append(stem)

        # Манифест (перезапись из SPECS + rig.json).
        base_raw = spec.get("specs_base")
        base = base_raw if isinstance(base_raw, dict) else {}
        bbox = (spec.get("measured_bbox_mm") or {}).get("size_mm")
        preview_src = os.path.join(PACK, "preview", f"{stem}.png")
        preview = None
        if os.path.exists(preview_src):
            shutil.copyfile(preview_src, os.path.join(PREVIEW_OUT, f"{stem}.png"))
            preview = f"previews/{stem}.png"
        entry = rig.get(stem) or {}
        manifest = {
            "stem": stem,
            "name": spec.get("name_ru") or stem,
            "category": category,
            "type": spec.get("type"),
            "manufacturer": base.get("manufacturer") or spec.get("manufacturer"),
            "model": base.get("model") or spec.get("model"),
            "powerW": spec.get("power_w"),
            "lumens": spec.get("lumens_lm"),
            "cctK": spec.get("cct_k"),
            "cri": spec.get("cri"),
            "beamAngleDeg": spec.get("beam_angle_deg") or spec.get("beam_angle"),
            "sizeMm": bbox,
            "weightKg": spec.get("weight_kg"),
            "minHeightMm": spec.get("min_height_mm"),
            "maxHeightMm": spec.get("max_height_mm"),
            "loadKg": spec.get("load_kg"),
            "mount": spec.get("mount"),
            "glb": f"models/catalog/{stem}.glb",
            "preview": preview,
            "sourceNote": "rigged blend (Blender 5.x), nodes preserved",
            "rigProps": entry.get("props") or {},
            "rigBones": [
                {
                    "name": b.get("name"),
                    "prop": b.get("prop"),
                    "sign": b.get("sign", 1),
                    "rot_local": b.get("rot_local"),
                    "parts": b.get("parts") or [],
                }
                for b in (entry.get("bones") or [])
                if b.get("prop") and b.get("parts")
            ],
            "blendObjects": data.get("objects") or [],
        }
        with open(os.path.join(CATALOG_OUT, f"{stem}.json"), "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=1)

    # Индекс сливаем с существующим (в каталоге живёт и второй пак — город/мебель).
    index_path = os.path.join(CATALOG_OUT, "index.json")
    merged = set(ok)
    if os.path.exists(index_path):
        try:
            with open(index_path, encoding="utf-8") as f:
                merged.update(json.load(f).get("stems") or [])
        except Exception:
            pass
    index = {
        "generatedFrom": "Film Lighting Pack SPECS.json + rigged blend conversion (merged with city pack)",
        "blenderNote": "All stems from rigged/*.blend via Blender 5.x converter",
        "stems": sorted(merged),
    }
    with open(os.path.join(CATALOG_OUT, "index.json"), "w", encoding="utf-8") as f:
        json.dump(index, f, ensure_ascii=False, indent=1)
    print(f"DONE ok={len(ok)}/{len(stems)} fail={fail}", flush=True)
    return 0 if not fail else 1


if __name__ == "__main__":
    sys.exit(main())
