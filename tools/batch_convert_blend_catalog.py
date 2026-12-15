"""Фаза B/C: батч конвертации rigged/*.blend -> GLB (Blender 5.x) + rig-манифесты.

Источник истины по ригам — rig.json пака (props с лимитами + кости с частями).
Манифесты дописываются в assets/catalog/<stem>.json (поля rigProps/rigBones),
GLB перезаписывают STL-fallback версии в assets/web3d/models/catalog/.
Запуск: python tools/batch_convert_blend_catalog.py [blender.exe]
"""

import json
import os
import subprocess
import sys

BLENDER = sys.argv[1] if len(sys.argv) > 1 else r"C:\Program Files\Blender Foundation\Blender 4.2\blender.exe"
PACK = r"F:\Gesus Studio\3d models gafferspad"
REPO = r"F:\GaffersPad-windows"
CONVERTER = os.path.join(REPO, "tools", "convert_blend_to_glb.py")
GLB_OUT = os.path.join(REPO, "assets", "web3d", "models", "catalog")
CATALOG_OUT = os.path.join(REPO, "assets", "catalog")

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import batch_convert_catalog as stl_batch  # noqa: E402  (списки подвыборки)


def main() -> int:
    os.makedirs(GLB_OUT, exist_ok=True)
    with open(os.path.join(PACK, "rig.json"), encoding="utf-8") as f:
        rig = json.load(f)

    ok, fail = [], []
    for stem, category, target in stl_batch.CATEGORIES:
        blend = os.path.join(PACK, "rigged", f"{stem}.blend")
        glb = os.path.join(GLB_OUT, f"{stem}.glb")
        if not os.path.exists(blend):
            print(f"MISS {stem} (no blend)", flush=True)
            fail.append(stem)
            continue
        r = subprocess.run(
            [BLENDER, "--background", "--python", CONVERTER, "--", blend, glb, str(target)],
            capture_output=True,
            text=True,
        )
        report = next(
            (ln for ln in (r.stdout or "").splitlines() if "CONVERT_REPORT" in ln), None
        )
        if not report:
            print(f"FAIL {stem}\n{(r.stderr or '')[-800:]}", flush=True)
            fail.append(stem)
            continue
        data = json.loads(report.split("CONVERT_REPORT ", 1)[1])
        print(f"OK {stem} tris={data['triangles']} objects={len(data['objects'])}", flush=True)
        ok.append(stem)

        # Манифест: дополняем rig из rig.json.
        mpath = os.path.join(CATALOG_OUT, f"{stem}.json")
        manifest = {}
        if os.path.exists(mpath):
            with open(mpath, encoding="utf-8") as f:
                manifest = json.load(f)
        entry = rig.get(stem) or {}
        manifest["rigProps"] = entry.get("props") or {}
        manifest["rigBones"] = [
            {
                "name": b.get("name"),
                "prop": b.get("prop"),
                "sign": b.get("sign", 1),
                "rot_local": b.get("rot_local"),
                "parts": b.get("parts") or [],
            }
            for b in (entry.get("bones") or [])
            if b.get("prop") and b.get("parts")
        ]
        manifest["sourceNote"] = "rigged blend (Blender 5.x), nodes preserved"
        manifest["blendObjects"] = data["objects"]
        with open(mpath, "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=1)

    print(f"DONE ok={len(ok)} fail={fail}", flush=True)
    return 0 if not fail else 1


if __name__ == "__main__":
    sys.exit(main())
