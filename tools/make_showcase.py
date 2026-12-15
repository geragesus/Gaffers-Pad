import copy
import json
import math
import pathlib

BASE = pathlib.Path(r"F:\GaffersPad-windows")
src = json.loads((BASE / "docs" / "examples" / "kitchen-example.gpd").read_text(encoding="utf-8"))

def manifest(stem):
    return json.loads((BASE / "assets" / "catalog" / f"{stem}.json").read_text(encoding="utf-8"))

def first_number(v, default):
    if isinstance(v, (int, float)):
        return float(v)
    if isinstance(v, str):
        import re
        m = re.search(r"\d+(?:\.\d+)?", v.replace(",", "."))
        return float(m.group(0)) if m else default
    return default

FRESNEL = manifest("03_fresnel")
LED = manifest("04_led_panel_600x400")

def fixture_from(template, fid, stem, man, pos, rot, power, stand_id):
    f = copy.deepcopy(template)
    f["id"] = fid
    f["model"] = man.get("model") or man["name"]
    f["manufacturer"] = man.get("manufacturer") or ""
    f["position"] = pos
    f["rotation"] = rot
    f["power"] = power
    f["catalogStem"] = stem
    if "standId" in f or stand_id:
        f["standId"] = stand_id
    beam = first_number(man.get("beamAngleDeg"), 45.0)
    f["photometricData"] = {
        "lumens": float(man.get("lumens") or 1000),
        "beamAngle": beam,
        "fieldAngle": max(10.0, min(170.0, beam * 1.8)),
        "colorTemperature": int(first_number(man.get("cctK"), 3200)),
    }
    return f

def aim_deg(x, y, tx, ty):
    return round(math.degrees(math.atan2(-(ty - y), tx - x)), 1)

STAND1 = {
    "id": "showcase-stand-1", "type": "crank",
    "position": {"x": 0.9, "y": 2.9},
    "currentHeight": 2.8, "maxHeight": 3.2, "minHeight": 1.2,
    "footprint": {"width": 0.9, "height": 0.9},
    "catalogStem": "16_crank_stand",
}
STAND2 = {
    "id": "showcase-stand-2", "type": "combo",
    "position": {"x": 4.1, "y": 2.7},
    "currentHeight": 2.4, "maxHeight": 3.0, "minHeight": 1.0,
    "footprint": {"width": 0.8, "height": 0.8},
    "catalogStem": "12_combo_stand",
}

loc = src["locations"][0]
orig_fixtures = (loc.get("baseLighting") or {}).get("fixtures") or []
tpl = orig_fixtures[0] if orig_fixtures else {
    "id": "x", "model": "X", "position": {"x": 0, "y": 0, "z": 2.5},
    "rotation": 0, "power": 0.8,
    "photometricData": {"lumens": 1000, "beamAngle": 45, "fieldAngle": 80, "colorTemperature": 3200},
}
tpl2 = orig_fixtures[1] if len(orig_fixtures) > 1 else tpl

fresnel = fixture_from(
    tpl, orig_fixtures[0].get("id", "showcase-fixture-fresnel") if orig_fixtures else "showcase-fixture-fresnel",
    "03_fresnel", FRESNEL,
    {"x": 0.9, "y": 2.9, "z": 2.8}, aim_deg(0.9, 2.9, 2.2, 2.0), 0.85, "showcase-stand-1",
)
led = fixture_from(
    tpl2, orig_fixtures[1].get("id", "showcase-fixture-led") if len(orig_fixtures) > 1 else "showcase-fixture-led",
    "04_led_panel_600x400", LED,
    {"x": 4.1, "y": 2.7, "z": 2.4}, aim_deg(4.1, 2.7, 2.2, 2.0), 0.7, "showcase-stand-2",
)
SHOWCASE_FIXTURES = [fresnel, led]
SHOWCASE_STANDS = [STAND1, STAND2]

loc["baseLighting"] = {"fixtures": copy.deepcopy(SHOWCASE_FIXTURES), "stands": copy.deepcopy(SHOWCASE_STANDS)}

FURNITURE_STEMS = {
    "Стол": "furniture_dining_table_rect",
    "Стул": "furniture_dining_chair",
    "Шкаф": "furniture_wardrobe_2door",
}
ACTOR_STEMS = {
    "Анна": "96_actor_female_standing",
    "Борис": "95_actor_male_standing",
}

def walk(node):
    if isinstance(node, dict):
        # Актёры по имени
        if node.get("name") in ACTOR_STEMS and "position" in node and "height" in node or (
            node.get("name") in ACTOR_STEMS and "characterId" in node
        ):
            node["catalogStem"] = ACTOR_STEMS[node["name"]]
        # Мебель по названию (словари с type+name+size)
        if node.get("name") in FURNITURE_STEMS and "size" in node and "type" in node:
            node["catalogStem"] = FURNITURE_STEMS[node["name"]]
        # Списки приборов/стоек заменяем каталожными в baseLighting и снимках legacy
        if (
            "fixtures" in node
            and isinstance(node.get("fixtures"), list)
            and node["fixtures"]
            and isinstance(node["fixtures"][0], dict)
            and "photometricData" in node["fixtures"][0]
        ):
            ids = [f.get("id") for f in node["fixtures"]]
            repl = copy.deepcopy(SHOWCASE_FIXTURES)
            for i, f in enumerate(repl):
                if i < len(ids) and ids[i]:
                    f["id"] = ids[i]
            node["fixtures"] = repl
        if "stands" in node and "fixtures" in node:
            node["stands"] = copy.deepcopy(SHOWCASE_STANDS)
        for v in node.values():
            walk(v)
    elif isinstance(node, list):
        for v in node:
            walk(v)

walk(src)

out = BASE / "docs" / "examples" / "showcase-example.gpd"
out.write_text(json.dumps(src, ensure_ascii=False, indent=1), encoding="utf-8")
print("wrote", out)

# Проверка: ключевые поля на месте
text = out.read_text(encoding="utf-8")
for needle in ("03_fresnel", "04_led_panel_600x400", "16_crank_stand", "96_actor_female_standing", "furniture_dining_table_rect"):
    print(needle, text.count(needle))
