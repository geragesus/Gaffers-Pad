"""Полная конвертация всех паков в каталог приложения (Фаза 3, все паки).

Источники: F:\\Gesus Studio\\{3d models gafferspad (Film), FurniturePack,
CityLocationPack, EpochHomesPack}. Выход: GLB в assets/web3d/models/catalog/
(+подпапки паков), манифесты assets/catalog/<pack>_<stem>.json (Film — без
префикса, совместимость), индекс переписывается после каждого пака.
Пропуск уже готовых GLB (повторные запуски безопасны).
Blender: портативный 5.0.1 из Temp, иначе системный 4.2 (файлы паков — 5.x).
"""

import json
import os
import shutil
import subprocess
import sys

PACKS_ROOT = r"F:\Gesus Studio"
REPO = r"F:\GaffersPad-windows"
CONVERTER = os.path.join(REPO, "tools", "convert_blend_to_glb.py")
GLB_BASE = os.path.join(REPO, "assets", "web3d", "models", "catalog")
CATALOG_OUT = os.path.join(REPO, "assets", "catalog")
PREVIEW_OUT = os.path.join(CATALOG_OUT, "previews")

CANDIDATES = [
    r"C:\Users\gesus\AppData\Local\Temp\kilo\blender501\blender-5.0.1-windows-x64\blender.exe",
    r"C:\Program Files\Blender Foundation\Blender 4.2\blender.exe",
]
BLENDER = next((p for p in CANDIDATES if os.path.exists(p)), CANDIDATES[-1])

FILM_BUDGETS = {
    "fixture": 8000, "stand": 6000, "modifier": 1500, "grip": 3000,
    "grip_frame": 3000, "fabric": 1500, "truss": 4000, "truss_grip": 3000,
    "camera": 4000, "camera_support": 4000, "lens": 2000, "stabilizer": 4000,
    "mount": 3000, "actor": 6000, "actor_base": 6000,
}


def budget_for_film(entry_type: str) -> int:
    if entry_type and entry_type.startswith("wardrobe"):
        return 1500
    return FILM_BUDGETS.get(entry_type or "", 4000)


def convert(blend: str, glb: str, target: int) -> dict | None:
    if os.path.exists(glb):
        return {"skipped": True}
    os.makedirs(os.path.dirname(glb), exist_ok=True)
    try:
        r = subprocess.run(
            [BLENDER, "--background", "--python", CONVERTER, "--", blend, glb, str(target)],
            capture_output=True, text=True, timeout=240,
        )
    except subprocess.TimeoutExpired:
        print(f"TIMEOUT {blend} (>240s, skipped)", flush=True)
        return None
    line = next((ln for ln in (r.stdout or "").splitlines() if "CONVERT_REPORT" in ln), None)
    if not line:
        print(f"FAIL {blend}\n{(r.stderr or '')[-600:]}", flush=True)
        return None
    return json.loads(line.split("CONVERT_REPORT ", 1)[1])


def humanize(stem: str) -> str:
    name = stem
    parts = name.split("_")
    if parts and parts[0].isdigit():
        parts = parts[1:]
    return " ".join(parts).replace("-", " ").strip().title() or stem


def write_index() -> None:
    stems = []
    for fn in sorted(os.listdir(CATALOG_OUT)):
        if fn.endswith(".json") and fn != "index.json":
            stems.append(fn[:-5])
    index = {
        "generatedFrom": "batch_convert_all_packs.py (film+furniture+city+epoch)",
        "blenderNote": "rigged blends via Blender 5.x; index grows per pack",
        "stems": stems,
    }
    with open(os.path.join(CATALOG_OUT, "index.json"), "w", encoding="utf-8") as f:
        json.dump(index, f, ensure_ascii=False, indent=1)


def film_manifest(stem: str, specs: dict, rig: dict, report: dict) -> dict:
    e = specs.get(stem, {})
    base_raw = e.get("specs_base")
    base = base_raw if isinstance(base_raw, dict) else {}
    bbox = (e.get("measured_bbox_mm") or {}).get("size_mm")
    # Категория каталога по типу SPECS.
    t = e.get("type") or ""
    if t == "stand":
        category = "stands"
    elif t == "fixture":
        category = "fixtures"
    elif t in ("modifier", "grip", "grip_frame", "fabric", "mount"):
        category = "modifiers"
    elif t in ("truss", "truss_grip", "camera_support", "camera", "lens", "stabilizer"):
        category = "rig_parts"
    elif t in ("actor", "actor_base"):
        category = "actors"
    elif t.startswith("wardrobe"):
        category = "wardrobe"
    else:
        category = "misc"
    preview_src = os.path.join(PACKS_ROOT, "3d models gafferspad", "preview", f"{stem}.png")
    preview = None
    if os.path.exists(preview_src):
        os.makedirs(PREVIEW_OUT, exist_ok=True)
        shutil.copyfile(preview_src, os.path.join(PREVIEW_OUT, f"{stem}.png"))
        preview = f"previews/{stem}.png"
    r = rig.get(stem) or {}
    return {
        "stem": stem,
        "pack": "film",
        "name": e.get("name_ru") or humanize(stem),
        "category": category,
        "type": t or None,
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
        "rigProps": r.get("props") or {},
        "rigBones": [
            {"name": b.get("name"), "prop": b.get("prop"), "sign": b.get("sign", 1),
             "rot_local": b.get("rot_local"), "parts": b.get("parts") or []}
            for b in (r.get("bones") or []) if b.get("prop") and b.get("parts")
        ],
        "sourceNote": "rigged blend (Blender 5.x), nodes preserved",
        "blendObjects": report.get("objects"),
        "triangles": report.get("triangles"),
    }


def simple_manifest(pack: str, stem: str, category: str, glb_rel: str, report: dict) -> dict:
    return {
        "stem": stem,
        "pack": pack,
        "name": humanize(stem),
        "category": category,
        "type": None,
        "manufacturer": None,
        "model": None,
        "powerW": None,
        "lumens": None,
        "cctK": None,
        "cri": None,
        "beamAngleDeg": None,
        "sizeMm": report.get("bbox_mm"),
        "weightKg": None,
        "minHeightMm": None,
        "maxHeightMm": None,
        "loadKg": None,
        "mount": None,
        "glb": glb_rel,
        "preview": None,
        "rigProps": {},
        "rigBones": [],
        "sourceNote": f"{pack} pack blend (Blender 5.x)",
        "blendObjects": report.get("objects"),
        "triangles": report.get("triangles"),
    }


def save_manifest(filename: str, data: dict) -> None:
    with open(os.path.join(CATALOG_OUT, filename), "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)


def main() -> int:
    os.makedirs(GLB_BASE, exist_ok=True)
    os.makedirs(CATALOG_OUT, exist_ok=True)
    film_root = os.path.join(PACKS_ROOT, "3d models gafferspad")
    with open(os.path.join(film_root, "SPECS.json"), encoding="utf-8") as f:
        specs = json.load(f)
    with open(os.path.join(film_root, "rig.json"), encoding="utf-8") as f:
        rig = json.load(f)

    # --- Film pack: все стволы с блендами ---
    film_stems = sorted(
        fn[:-6] for fn in os.listdir(os.path.join(film_root, "rigged"))
        if fn.endswith(".blend") and not fn.endswith(".blend1")
    )
    # 09_frost_frame — параметрическое семейство, не отдельный ствол.
    film_stems = [s for s in film_stems if s != "09_frost_frame"]
    for stem in film_stems:
        glb = os.path.join(GLB_BASE, f"{stem}.glb")
        entry_type = (specs.get(stem) or {}).get("type") or ""
        report = convert(
            os.path.join(film_root, "rigged", f"{stem}.blend"),
            glb,
            budget_for_film(entry_type),
        )
        if report is None:
            continue
        if not report.get("skipped"):
            print(f"FILM {stem} tris={report.get('triangles')}", flush=True)
        save_manifest(f"{stem}.json", film_manifest(stem, specs, rig, report))
    write_index()
    print("FILM DONE", flush=True)

    # --- FurniturePack: весь корень ---
    furn_root = os.path.join(PACKS_ROOT, "FurniturePack")
    for fn in sorted(os.listdir(furn_root)):
        if not fn.endswith(".blend") or fn.endswith(".blend1"):
            continue
        stem = fn[:-6]
        rel = f"furniture/{stem}"
        glb = os.path.join(GLB_BASE, "furniture", f"{stem}.glb")
        report = convert(os.path.join(furn_root, fn), glb, 4000)
        if report is None:
            continue
        if not report.get("skipped"):
            print(f"FURNITURE {stem} tris={report.get('triangles')}", flush=True)
        save_manifest(f"furniture_{stem}.json",
                      simple_manifest("furniture", stem, "furniture",
                                      f"models/catalog/{rel}.glb", report))
    write_index()
    print("FURNITURE DONE", flush=True)

    # --- CityLocationPack: корень + roads ---
    city_root = os.path.join(PACKS_ROOT, "CityLocationPack")
    city_files = []
    for dirpath, _dirs, files in os.walk(city_root):
        if "textures" in dirpath:
            continue
        for fn in sorted(files):
            if fn.endswith(".blend") and not fn.endswith(".blend1"):
                city_files.append(os.path.join(dirpath, fn))
    for blend in sorted(city_files):
        rel_path = os.path.relpath(blend, city_root)
        stem = os.path.splitext(os.path.basename(blend))[0]
        sub = os.path.dirname(rel_path)
        glb_rel = f"models/catalog/city/{sub}/{stem}.glb" if sub else f"models/catalog/city/{stem}.glb"
        glb = os.path.join(GLB_BASE, "city", sub, f"{stem}.glb") if sub else os.path.join(GLB_BASE, "city", f"{stem}.glb")
        report = convert(blend, glb, 6000)
        if report is None:
            continue
        if not report.get("skipped"):
            print(f"CITY {rel_path} tris={report.get('triangles')}", flush=True)
        flat = (sub + "_" + stem) if sub else stem
        save_manifest(f"city_{flat}.json",
                      simple_manifest("city", stem, "city", glb_rel, report))
    write_index()
    print("CITY DONE", flush=True)

    # --- EpochHomesPack: sections + assembled, затем decor ---
    epoch_root = os.path.join(PACKS_ROOT, "EpochHomesPack")
    for sub, category in (("sections", "architecture"), ("assembled", "architecture"), ("decor", "decor")):
        subdir = os.path.join(epoch_root, sub)
        if not os.path.isdir(subdir):
            continue
        for fn in sorted(os.listdir(subdir)):
            if not fn.endswith(".blend") or fn.endswith(".blend1"):
                continue
            stem = fn[:-6]
            glb = os.path.join(GLB_BASE, "epoch", sub, f"{stem}.glb")
            report = convert(os.path.join(subdir, fn), glb, 6000 if category == "architecture" else 2000)
            if report is None:
                continue
            if not report.get("skipped"):
                print(f"EPOCH {sub}/{stem} tris={report.get('triangles')}", flush=True)
            save_manifest(
                f"epoch_{sub}_{stem}.json",
                simple_manifest("epoch", stem, category,
                                f"models/catalog/epoch/{sub}/{stem}.glb", report),
            )
        write_index()
        print(f"EPOCH {sub} DONE", flush=True)

    write_index()
    print("ALL DONE", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
