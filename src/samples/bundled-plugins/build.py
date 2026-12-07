"""Rebuild trusted application assets only; external SDK still rejects reserved IDs."""
from pathlib import Path
import gzip
import json
import zipfile

root = Path(__file__).resolve().parent
output = root.parents[1] / "Luotopia-app" / "assets" / "system_plugins"
output.mkdir(parents=True, exist_ok=True)
for source in sorted(p for p in root.iterdir() if p.is_dir()):
    manifest = json.loads((source / "manifest.json").read_text(encoding="utf-8"))
    assert manifest["id"].startswith("luotopia.")
    assert manifest["apiVersion"] == 3 and manifest.get("aiTools"), f"{source.name} must declare aiTools"
    assert {p.name for p in source.iterdir()} == {"manifest.json", "main.js", "LICENSE.txt"}
    target = output / f"{source.name}-{manifest['version']}.luoplugin"
    with zipfile.ZipFile(target, "w") as archive:
        for name in ("manifest.json", "main.js", "LICENSE.txt"):
            entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            entry.compress_type = zipfile.ZIP_DEFLATED
            data = (source / name).read_bytes()
            if source.name == "audit-course" and name == "main.js":
                snapshot = root.parents[1] / "Luotopia-data/school-timetable/2025-2026-3.json.gz"
                with gzip.open(snapshot, "rt", encoding="utf-8") as stream:
                    rows = json.load(stream)["items"]
                weekdays = ("mon", "tue", "wen", "thu", "fri", "sat", "sun")
                labels = "一二三四五六日"
                classes = {}
                for row in rows:
                    class_id = row["jxbmc"]
                    course = classes.setdefault(class_id, {
                        "id": class_id, "name": row["kcmc"], "teachers": [],
                        "schedule": [], "notes": [], "slots": [],
                    })
                    for field in ("jsxm", "qtjs"):
                        for teacher in (row.get(field) or "").split(","):
                            teacher = teacher.strip()
                            if teacher and teacher not in course["teachers"]:
                                course["teachers"].append(teacher)
                    for key, label in zip(weekdays, labels):
                        if row.get(key):
                            slot = f"周{label} {row[key]}"
                            if slot not in course["schedule"]:
                                course["schedule"].append(slot)
                            raw_slot = {"day": weekdays.index(key) + 1, "raw": row[key]}
                            if raw_slot not in course["slots"]:
                                course["slots"].append(raw_slot)
                    note = row.get("xkbz")
                    if note and note not in course["notes"]:
                        course["notes"].append(note)
                courses = list(classes.values())
                marker = b"/* TIMETABLE_SNAPSHOT */ []"
                if data.count(marker) != 1:
                    raise ValueError("Missing timetable snapshot marker")
                data = data.replace(marker, json.dumps(courses, ensure_ascii=False).encode("utf-8"))
            archive.writestr(entry, data)
    print(target.name)
