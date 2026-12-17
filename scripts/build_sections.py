#!/usr/bin/env python3
"""Buduje assets/sections.json z danych OpenStreetMap (+ ręczne poprawki).

OSM: relacje type=enforcement + enforcement=average_speed,
członkowie "from" (bramka początkowa) i "to" (bramka końcowa).
Limit: tag maxspeed relacji, a jeśli go nie ma - maxspeed drogi przy bramce.

Użycie:
  python3 scripts/build_sections.py                 # pobiera z Overpass
  python3 scripts/build_sections.py --offline A B   # testowo z plików JSON
Uruchamiane automatycznie w GitHub Actions. Bez zewnętrznych bibliotek.
"""
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request
from collections import Counter
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sections.json")
MANUAL = os.path.join(ROOT, "data", "manual_sections.json")
REPORT = os.path.join(ROOT, "data", "report.md")

ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]

Q_RELATIONS = """
[out:json][timeout:300];
area["ISO3166-1"="PL"][admin_level=2]->.pl;
rel["type"="enforcement"]["enforcement"="average_speed"](area.pl)->.r;
.r out body;
node(r.r);
out body;
"""

Q_ROADS = """
[out:json][timeout:300];
node(id:{ids})->.ns;
foreach.ns->.n(
  .n out ids;
  way(around.n:30)["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential)$"];
  out tags;
);
"""

SPECIAL_LIMITS = {
    "pl:motorway": 140,
    "pl:expressway": 120,
    "pl:rural": 90,
    "pl:urban": 50,
    "pl:living_street": 20,
}
FALLBACK_BY_HIGHWAY = {"motorway": 140, "trunk": 120}


def overpass(query):
    data = urllib.parse.urlencode({"data": query}).encode()
    last = None
    for url in ENDPOINTS:
        for attempt in range(2):
            try:
                req = urllib.request.Request(
                    url, data=data,
                    headers={"User-Agent": "opp-asystent-build/0.1"})
                with urllib.request.urlopen(req, timeout=360) as r:
                    raw = r.read().decode("utf-8", "replace")
                try:
                    return json.loads(raw)
                except ValueError:
                    raise RuntimeError("odpowiedź nie-JSON: " + re.sub(r"\s+", " ", raw)[:300])
            except Exception as e:  # noqa: BLE001
                last = e
                print(f"  Overpass {url} próba {attempt + 1}: {e}", file=sys.stderr)
                time.sleep(10)
    raise RuntimeError(f"Overpass niedostępny: {last}")


def parse_speed(v):
    if not v:
        return None
    v = v.strip().lower()
    if v in SPECIAL_LIMITS:
        return SPECIAL_LIMITS[v]
    m = re.match(r"^(\d{2,3})(\s*km/h)?$", v)
    return int(m.group(1)) if m else None


def nice_ref(ref):
    """'11;78' -> 'DK 11/78', 'S7' -> 'S7', 'A4;S7' -> 'A4/S7'."""
    parts = [p.strip() for p in ref.replace(",", ";").split(";") if p.strip()]
    if parts and all(p.isdigit() for p in parts):
        return "DK " + "/".join(parts)
    return "/".join(parts)


def road_info(roads_json):
    """{node_id: (limit or None, highway, ref)} z wyniku zapytania Q_ROADS."""
    info, cur, ways = {}, None, []

    def flush():
        if cur is None:
            return
        main = [w for w in ways if not w.get("highway", "").endswith("_link")] or ways
        speeds = Counter(s for s in (parse_speed(w.get("maxspeed")) for w in main) if s)
        hw = Counter(w.get("highway") for w in main).most_common(1)
        refs = Counter(w.get("ref") for w in main if w.get("ref")).most_common(1)
        info[cur] = (
            speeds.most_common(1)[0][0] if speeds else None,
            hw[0][0] if hw else None,
            refs[0][0] if refs else None,
        )

    for el in roads_json.get("elements", []):
        if el["type"] == "node":
            flush()
            cur, ways = el["id"], []
        elif el["type"] == "way":
            ways.append(el.get("tags", {}))
    flush()
    return info


def build(rel_json, roads_json):
    nodes = {e["id"]: e for e in rel_json["elements"] if e["type"] == "node"}
    rels = [e for e in rel_json["elements"] if e["type"] == "relation"]
    roads = road_info(roads_json) if roads_json else {}
    sections, skipped, guessed = [], [], []

    for r in rels:
        tags = r.get("tags", {})
        mem = r.get("members", [])
        frm = [m for m in mem if m["role"] == "from" and m["type"] == "node"]
        to = [m for m in mem if m["role"] == "to" and m["type"] == "node"]
        rid = r["id"]
        if len(frm) != 1 or len(to) != 1:
            roles = Counter(m["role"] + "/" + m["type"] for m in mem)
            skipped.append((rid, tags.get("name", ""), f"brak jednoznacznych from/to: {dict(roles)}"))
            continue
        a, b = nodes.get(frm[0]["ref"]), nodes.get(to[0]["ref"])
        if not a or not b:
            skipped.append((rid, tags.get("name", ""), "brak współrzędnych bramek"))
            continue

        limit = parse_speed(tags.get("maxspeed"))
        lim_src = "relacja"
        rinfo = roads.get(a["id"], (None, None, None))
        if limit is None and rinfo[0]:
            limit, lim_src = rinfo[0], "droga"
        if limit is None and rinfo[1] in FALLBACK_BY_HIGHWAY:
            limit, lim_src = FALLBACK_BY_HIGHWAY[rinfo[1]], "zgadnięty"
        if limit is None:
            skipped.append((rid, tags.get("name", ""), "nieznany limit prędkości"))
            continue

        name = tags.get("name") or tags.get("description")
        if not name:
            ref = rinfo[2]
            name = f"{nice_ref(ref)}, odcinkowy pomiar" if ref else "Odcinkowy pomiar prędkości"
        sec = {
            "id": f"osm-{rid}",
            "name": name,
            "limit": limit,
            "start": [round(a["lat"], 6), round(a["lon"], 6)],
            "end": [round(b["lat"], 6), round(b["lon"], 6)],
            "source": f"osm:{lim_src}",
        }
        if lim_src == "zgadnięty":
            guessed.append((rid, name, limit))
        sections.append(sec)
    return sections, skipped, guessed, len(rels)


def merge_manual(sections):
    if not os.path.exists(MANUAL):
        return sections, 0
    with open(MANUAL, encoding="utf-8") as f:
        man = json.load(f)
    disabled = set(man.get("disable", []))
    by_id = {s["id"]: s for s in sections if s["id"] not in disabled}
    n = 0
    for s in man.get("sections", []):
        s = dict(s)
        s.setdefault("source", "ręczny")
        by_id[s["id"]] = s
        n += 1
    return list(by_id.values()), n


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--offline":
        rel_json = json.load(open(sys.argv[2], encoding="utf-8"))
        roads_json = json.load(open(sys.argv[3], encoding="utf-8")) if len(sys.argv) > 3 else None
    else:
        print("Pobieram relacje odcinkowych pomiarów z OSM…")
        rel_json = overpass(Q_RELATIONS)
        n_rel = sum(1 for e in rel_json["elements"] if e["type"] == "relation")
        print(f"Relacji: {n_rel}")
        from_ids = set()
        for r in rel_json["elements"]:
            if r["type"] == "relation":  # także dla numeru drogi w nazwie
                for m in r.get("members", []):
                    if m["role"] == "from" and m["type"] == "node":
                        from_ids.add(m["ref"])
        roads_json = {"elements": []}
        ids = sorted(from_ids)
        print(f"Pobieram drogi przy {len(ids)} bramkach…")
        for i in range(0, len(ids), 40):
            chunk = ids[i:i + 40]
            try:
                part = overpass(Q_ROADS.format(ids=",".join(map(str, chunk))))
                roads_json["elements"] += part.get("elements", [])
            except RuntimeError as e:
                print(f"  porcja {i // 40 + 1}: pominięta ({e})", file=sys.stderr)
            time.sleep(2)

    sections, skipped, guessed, total = build(rel_json, roads_json)

    # Zapasowe serwery Overpass bywają nieaktualne. Jeśli wynik jest wyraźnie
    # mniejszy niż poprzednia lista, nie kasujemy odcinków - zostawiamy brakujące.
    kept_old = 0
    try:
        prev = json.load(open(OUT, encoding="utf-8")).get("sections", [])
    except Exception:  # noqa: BLE001
        prev = []
    prev_osm = [p for p in prev if str(p.get("id", "")).startswith("osm-")]
    if prev_osm and len(sections) < 0.95 * len(prev_osm):
        have = {s["id"] for s in sections}
        for p in prev_osm:
            if p["id"] not in have:
                sections.append(p)
                kept_old += 1
        print(f"UWAGA: serwer zwrócił mniej odcinków ({total} relacji), "
              f"zachowano {kept_old} z poprzedniej listy.")

    sections, n_manual = merge_manual(sections)
    sections.sort(key=lambda s: s["name"])

    out = {
        "generated": datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
        "attribution": "© OpenStreetMap contributors (ODbL)",
        "count": len(sections),
        "sections": sections,
    }
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    # Jeden odcinek na linię - czytelne różnice w historii zmian.
    head = {k: v for k, v in out.items() if k != "sections"}
    body = ",\n".join("  " + json.dumps(s, ensure_ascii=False) for s in sections)
    text = json.dumps(head, ensure_ascii=False)[:-1] + ', "sections": [\n' + body + "\n]}\n"
    json.loads(text)  # kontrola poprawności
    with open(OUT, "w", encoding="utf-8") as f:
        f.write(text)

    lines = [
        "# Raport danych odcinkowych pomiarów", "",
        f"Wygenerowano: {out['generated']}", "",
        f"- relacji w OSM: {total}",
        f"- odcinków w aplikacji: {len(sections)} (w tym ręcznych: {n_manual})",
        f"- pominiętych: {len(skipped)}",
        f"- zachowanych z poprzedniej listy (nieaktualny serwer): {kept_old}",
        f"- ze zgadniętym limitem: {len(guessed)}", "",
    ]
    if guessed:
        lines += ["## Limit zgadnięty z typu drogi (sprawdź!)", ""]
        lines += [f"- [{n}](https://www.openstreetmap.org/relation/{i}) → {l} km/h" for i, n, l in guessed]
        lines.append("")
    if skipped:
        lines += ["## Pominięte", ""]
        lines += [f"- [{i}](https://www.openstreetmap.org/relation/{i}) {n}: {why}" for i, n, why in skipped]
    with open(REPORT, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print("\n".join(lines[:9]))


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as e:
        # Brak sieci - zostawiamy poprzednią listę, żeby budowanie i tak przeszło.
        print(f"UWAGA: {e}. Zostaje poprzednia lista odcinków.", file=sys.stderr)
        sys.exit(0)
