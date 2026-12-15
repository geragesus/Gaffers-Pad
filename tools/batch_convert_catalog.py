"""Фаза B/C (PROMPT_RIG_BUILDER): батч конвертации подвыборки каталога.

STL (models/) -> GLB через Blender 4.2 (convert_stl_to_glb.py; rigged/*.blend
пака — Blender 5.3, локально не открываются) + манифесты из SPECS.json.
Выход: assets/web3d/models/catalog/<stem>.glb, assets/catalog/<stem>.json,
assets/catalog/previews/<stem>.png (если есть в паке), assets/catalog/index.json.

Подвыборка v1 (ходовой минимум): стойки 01,02,12-20; приборы 03-08,21-32,
41-45,47,48; модификаторы/грип 09a-c,10,11. Полный путь с узлами рига —
после установки Blender 5.x (convert_blend_to_glb.py).
"""

import json
import os
import shutil
import subprocess
import sys

BLENDER = r"C:\Program Files\Blender Foundation\Blender 4.2\blender.exe"
PACK = r"F:\Gesus Studio\3d models gafferspad"
REPO = r"F:\GaffersPad-windows"
CONVERTER = os.path.join(REPO, "tools", "convert_stl_to_glb.py")
GLB_OUT = os.path.join(REPO, "assets", "web3d", "models", "catalog")
CATALOG_OUT = os.path.join(REPO, "assets", "catalog")
PREVIEW_OUT = os.path.join(CATALOG_OUT, "previews")

STANDS = [
    "01_tripod_stand", "02_cstand", "12_combo_stand", "13_lowboy",
    "14_baby_stand", "15_mini_stand", "16_crank_stand", "17_boom_stand",
    "18_rolling_stand", "19_turtle_cstand", "20_ceiling_mount",
]
FIXTURES = [
    "03_fresnel", "04_led_panel_600x400", "05_led_flat_1200x1200",
    "06_reflector_bowl", "07_snoot", "08_softbox_800x600",
    "21_amaran_cob60", "22_aputure_300d", "23_aputure_600d",
    "24_arriskypanel_s60", "25_arri_m18", "26_arri_orbiter",
    "27_amaran_f22c_mat", "28_tube_rgb_1200", "29_amaran_p60c",
    "30_aputure_mc_mini", "31_strobe_b10", "32_cob_fresnel_attach",
    "41_profile_spot", "42_par_can", "43_octa_softbox", "44_beauty_dish",
    "45_lantern", "47_moving_head", "48_tube_rgb_600",
]
MODIFIERS = [
    "09a_frost_1200x1200", "09b_frost_1800x1200", "09c_frost_600x600",
    "10_flag", "11_floppy",
]

CATEGORIES = (
    [(s, "stands", 6000) for s in STANDS]
    + [(s, "fixtures", 8000) for s in FIXTURES]
    + [(s, "modifiers", 1500) for s in MODIFIERS]
)


def convert(stem: str, target: int) -> bool:
    stl = os.path.join(PACK, "models", f"{stem}.stl")
    glb = os.path.join(GLB_OUT, f"{stem}.glb")
    if os.path.exists(glb):
        print(f"SKIP {stem} (glb exists)", flush=True)
        return True
    if not os.path.exists(stl):
        print(f"MISS {stem} (no stl)", flush=True)
        return False
    r = subprocess.run(
        [BLENDER, "--background", "--python", CONVERTER, "--", stl, glb, str(target)],
        capture_output=True,
        text=True,
    )
    report = next(
        (ln for ln in (r.stdout or "").splitlines() if "CONVERT_REPORT" in ln), None
    )
    if report:
        print(report, flush=True)
        return True
    print(f"FAIL {stem}\n{(r.stderr or '')[-1200:]}", flush=True)
    return False


def manifest(stem: str, category: str, specs: dict) -> dict:
    e = specs.get(stem, {})
    base_raw = e.get("specs_base")
    base = base_raw if isinstance(base_raw, dict) else {}
    bbox = (e.get("measured_bbox_mm") or {}).get("size_mm")
    preview_src = os.path.join(PACK, "preview", f"{stem}.png")
    preview = None
    if os.path.exists(preview_src):
        os.makedirs(PREVIEW_OUT, exist_ok=True)
        shutil.copyfile(preview_src, os.path.join(PREVIEW_OUT, f"{stem}.png"))
        preview = f"previews/{stem}.png"
    return {
        "stem": stem,
        "name": e.get("name_ru") or stem,
        "category": category,
        "type": e.get("type"),
        "manufacturer": base.get("manufacturer") or e.get("manufacturer"),
        "model": base.get("model") or e.get("model"),
        "powerW": e.get("power_w"),
        "lumens": e.get("lumens_lm"),
        "cctK": e.get("cct_k"),
        "cri": e.get("cri"),
        "beamAngleDeg": e.get("beam_angle_deg") or e.get("beam_angle"),
        "sizeMm": bbox,
        "weightKg": e.get("weight_kg"),
        "minHeightMm": e.get("min_height_mm"),
        "maxHeightMm": e.get("max_height_mm"),
        "loadKg": e.get("load_kg"),
        "mount": e.get("mount"),
        "glb": f"models/catalog/{stem}.glb",
        "preview": preview,
        "sourceNote": "STL fallback (Blender 4.2); rigged path needs Blender 5.x",
    }


def main() -> int:
    os.makedirs(GLB_OUT, exist_ok=True)
    os.makedirs(CATALOG_OUT, exist_ok=True)
    with open(os.path.join(PACK, "SPECS.json"), encoding="utf-8") as f:
        specs = json.load(f)

    ok, fail = [], []
    for stem, category, target in CATEGORIES:
        (ok if convert(stem, target) else fail).append(stem)

    entries = []
    stems_done = set(ok)
    for stem, category, _ in CATEGORIES:
        if stem not in stems_done:
            continue
        m = manifest(stem, category, specs)
        with open(os.path.join(CATALOG_OUT, f"{stem}.json"), "w", encoding="utf-8") as f:
            json.dump(m, f, ensure_ascii=False, indent=1)
        entries.append(stem)

    index = {
        "generatedFrom": "Film Lighting Pack SPECS.json + STL fallback conversion",
        "blenderNote": "rigged/*.blend require Blender 5.x; STL statics used meanwhile",
        "stems": entries,
    }
    with open(os.path.join(CATALOG_OUT, "index.json"), "w", encoding="utf-8") as f:
        json.dump(index, f, ensure_ascii=False, indent=1)

    print(f"DONE ok={len(ok)} fail={fail}", flush=True)
    return 0 if not fail else 1


if __name__ == "__main__":
    sys.exit(main())
