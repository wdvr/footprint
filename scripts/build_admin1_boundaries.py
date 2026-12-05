#!/usr/bin/env python3
"""Build the bundled subdivision boundaries added for issue #109.

Writes ios/Footprint/Resources/GeoData/<CC>_states.geojson for TR, SE, CN, IN,
ID, PL and CZ in the format the app reads (`state_code` "CC-CODE", `name`,
`country_code`, `type`), simplified to roughly 200 KB per file.

Sources (downloaded by hand, paths passed on the command line):
- Natural Earth 10m admin-1 v5.1.1 (public domain):
  https://naciscdn.org/naturalearth/10m/cultural/ne_10m_admin_1_states_provinces.zip
- Indonesia only: geoBoundaries gbOpen IDN ADM2 (BPS 2020, ODbL), simplified:
  https://www.geoboundaries.org/api/current/gbOpen/IDN/ADM2/
  Natural Earth still has 33 Indonesian provinces; the 38 current ones are
  dissolved from regencies (2012 North Kalimantan, 2022 Papua split).

Codes are ISO 3166-2. Poland and Czechia use their current numeric codes
(Natural Earth carries the retired letter codes).

    pip install shapely pyshp
    python3 scripts/build_admin1_boundaries.py --ne <dir>/ne_10m_admin_1_states_provinces.shp \
        --idn-adm2 <dir>/geoBoundaries-IDN-ADM2_simplified.geojson
"""

import argparse
import json
from pathlib import Path

import shapefile
import shapely
from shapely.geometry import mapping, shape
from shapely.ops import unary_union

ROOT = Path(__file__).resolve().parent.parent
GEO_DIR = ROOT / "ios/Footprint/Resources/GeoData"
MAX_BYTES = 230_000
# Indonesia has thousands of islands; a larger budget keeps coastal towns (Sorong, Waisai) inside.
MAX_BYTES_BY_COUNTRY = {"ID": 330_000}
SEPARATE_TERRITORIES = {"CN": ["HK", "MO"]}
SMALL_SUBDIVISION_AREA = 0.5  # square degrees
MAX_MIN_AREA = 0.002  # square degrees
GRID = 1e-4  # matches round_coords(places=4)

TR = {
    "01": "Adana",
    "02": "Adıyaman",
    "03": "Afyonkarahisar",
    "04": "Ağrı",
    "05": "Amasya",
    "06": "Ankara",
    "07": "Antalya",
    "08": "Artvin",
    "09": "Aydın",
    "10": "Balıkesir",
    "11": "Bilecik",
    "12": "Bingöl",
    "13": "Bitlis",
    "14": "Bolu",
    "15": "Burdur",
    "16": "Bursa",
    "17": "Çanakkale",
    "18": "Çankırı",
    "19": "Çorum",
    "20": "Denizli",
    "21": "Diyarbakır",
    "22": "Edirne",
    "23": "Elazığ",
    "24": "Erzincan",
    "25": "Erzurum",
    "26": "Eskişehir",
    "27": "Gaziantep",
    "28": "Giresun",
    "29": "Gümüşhane",
    "30": "Hakkâri",
    "31": "Hatay",
    "32": "Isparta",
    "33": "Mersin",
    "34": "Istanbul",
    "35": "İzmir",
    "36": "Kars",
    "37": "Kastamonu",
    "38": "Kayseri",
    "39": "Kırklareli",
    "40": "Kırşehir",
    "41": "Kocaeli",
    "42": "Konya",
    "43": "Kütahya",
    "44": "Malatya",
    "45": "Manisa",
    "46": "Kahramanmaraş",
    "47": "Mardin",
    "48": "Muğla",
    "49": "Muş",
    "50": "Nevşehir",
    "51": "Niğde",
    "52": "Ordu",
    "53": "Rize",
    "54": "Sakarya",
    "55": "Samsun",
    "56": "Siirt",
    "57": "Sinop",
    "58": "Sivas",
    "59": "Tekirdağ",
    "60": "Tokat",
    "61": "Trabzon",
    "62": "Tunceli",
    "63": "Şanlıurfa",
    "64": "Uşak",
    "65": "Van",
    "66": "Yozgat",
    "67": "Zonguldak",
    "68": "Aksaray",
    "69": "Bayburt",
    "70": "Karaman",
    "71": "Kırıkkale",
    "72": "Batman",
    "73": "Şırnak",
    "74": "Bartın",
    "75": "Ardahan",
    "76": "Iğdır",
    "77": "Yalova",
    "78": "Karabük",
    "79": "Kilis",
    "80": "Osmaniye",
    "81": "Düzce",
}
SE = {
    "AB": "Stockholm",
    "AC": "Västerbotten",
    "BD": "Norrbotten",
    "C": "Uppsala",
    "D": "Södermanland",
    "E": "Östergötland",
    "F": "Jönköping",
    "G": "Kronoberg",
    "H": "Kalmar",
    "I": "Gotland",
    "K": "Blekinge",
    "M": "Skåne",
    "N": "Halland",
    "O": "Västra Götaland",
    "S": "Värmland",
    "T": "Örebro",
    "U": "Västmanland",
    "W": "Dalarna",
    "X": "Gävleborg",
    "Y": "Västernorrland",
    "Z": "Jämtland",
}
CN = {
    "AH": "Anhui",
    "BJ": "Beijing",
    "CQ": "Chongqing",
    "FJ": "Fujian",
    "GD": "Guangdong",
    "GS": "Gansu",
    "GX": "Guangxi",
    "GZ": "Guizhou",
    "HA": "Henan",
    "HB": "Hubei",
    "HE": "Hebei",
    "HI": "Hainan",
    "HL": "Heilongjiang",
    "HN": "Hunan",
    "JL": "Jilin",
    "JS": "Jiangsu",
    "JX": "Jiangxi",
    "LN": "Liaoning",
    "NM": "Inner Mongolia",
    "NX": "Ningxia",
    "QH": "Qinghai",
    "SC": "Sichuan",
    "SD": "Shandong",
    "SH": "Shanghai",
    "SN": "Shaanxi",
    "SX": "Shanxi",
    "TJ": "Tianjin",
    "XJ": "Xinjiang",
    "XZ": "Tibet",
    "YN": "Yunnan",
    "ZJ": "Zhejiang",
}
IN = {
    "AN": "Andaman and Nicobar Islands",
    "AP": "Andhra Pradesh",
    "AR": "Arunachal Pradesh",
    "AS": "Assam",
    "BR": "Bihar",
    "CH": "Chandigarh",
    "CT": "Chhattisgarh",
    "DH": "Dadra and Nagar Haveli and Daman and Diu",
    "DL": "Delhi",
    "GA": "Goa",
    "GJ": "Gujarat",
    "HP": "Himachal Pradesh",
    "HR": "Haryana",
    "JH": "Jharkhand",
    "JK": "Jammu and Kashmir",
    "KA": "Karnataka",
    "KL": "Kerala",
    "LA": "Ladakh",
    "LD": "Lakshadweep",
    "MH": "Maharashtra",
    "ML": "Meghalaya",
    "MN": "Manipur",
    "MP": "Madhya Pradesh",
    "MZ": "Mizoram",
    "NL": "Nagaland",
    "OR": "Odisha",
    "PB": "Punjab",
    "PY": "Puducherry",
    "RJ": "Rajasthan",
    "SK": "Sikkim",
    "TG": "Telangana",
    "TN": "Tamil Nadu",
    "TR": "Tripura",
    "UP": "Uttar Pradesh",
    "UT": "Uttarakhand",
    "WB": "West Bengal",
}
CN_MUNICIPALITIES = {"BJ", "CQ", "SH", "TJ"}
CN_AUTONOMOUS_REGIONS = {"GX", "NM", "NX", "XJ", "XZ"}
IN_UNION_TERRITORIES = {"AN", "CH", "DH", "DL", "JK", "LA", "LD", "PY"}
ID = {
    "AC": "Aceh",
    "BA": "Bali",
    "BB": "Bangka Belitung Islands",
    "BE": "Bengkulu",
    "BT": "Banten",
    "GO": "Gorontalo",
    "JA": "Jambi",
    "JB": "West Java",
    "JI": "East Java",
    "JK": "Jakarta",
    "JT": "Central Java",
    "KB": "West Kalimantan",
    "KI": "East Kalimantan",
    "KR": "Riau Islands",
    "KS": "South Kalimantan",
    "KT": "Central Kalimantan",
    "KU": "North Kalimantan",
    "LA": "Lampung",
    "MA": "Maluku",
    "MU": "North Maluku",
    "NB": "West Nusa Tenggara",
    "NT": "East Nusa Tenggara",
    "PA": "Papua",
    "PB": "West Papua",
    "PD": "Southwest Papua",
    "PE": "Highland Papua",
    "PS": "South Papua",
    "PT": "Central Papua",
    "RI": "Riau",
    "SA": "North Sulawesi",
    "SB": "West Sumatra",
    "SG": "Southeast Sulawesi",
    "SN": "South Sulawesi",
    "SR": "West Sulawesi",
    "SS": "South Sumatra",
    "ST": "Central Sulawesi",
    "SU": "North Sumatra",
    "YO": "Yogyakarta",
}
# Provinces newer than Natural Earth's, by their member regencies (geoBoundaries shapeName).
ID_NEW_PROVINCES = {
    "KU": [
        "Bulungan",
        "Malinau",
        "Nunukan",
        "Tana Tidung",
        "Kota Tarakan",
    ],  # Law 20/2012
    "PS": ["Merauke", "Boven Digoel", "Mappi", "Asmat"],  # Law 14/2022
    "PT": [
        "Nabire",
        "Puncak Jaya",
        "Paniai",
        "Mimika",
        "Puncak",
        "Dogiyai",
        "Intan Jaya",
        "Deiyai",
    ],  # Law 15/2022
    "PE": [
        "Jayawijaya",
        "Pegunungan Bintang",
        "Yahukimo",
        "Tolikara",
        "Mamberamo Tengah",
        "Yalimo",
        "Lanny Jaya",
        "Nduga",
    ],  # Law 16/2022
    "PD": [
        "Sorong",
        "Kota Sorong",
        "Raja Ampat",
        "Sorong Selatan",
        "Maybrat",
        "Tambrauw",
    ],  # Law 29/2022
}
PL = {  # ISO 3166-2:PL numeric code: (Natural Earth letter code, name)
    "02": ("DS", "Lower Silesia"),
    "04": ("KP", "Kuyavia-Pomerania"),
    "06": ("LU", "Lublin"),
    "08": ("LB", "Lubusz"),
    "10": ("LD", "Łódź"),
    "12": ("MA", "Lesser Poland"),
    "14": ("MZ", "Masovia"),
    "16": ("OP", "Opole"),
    "18": ("PK", "Subcarpathia"),
    "20": ("PD", "Podlaskie"),
    "22": ("PM", "Pomerania"),
    "24": ("SL", "Silesia"),
    "26": ("SK", "Holy Cross"),
    "28": ("WN", "Warmia-Masuria"),
    "30": ("WP", "Greater Poland"),
    "32": ("ZP", "West Pomerania"),
}
CZ = {  # ISO 3166-2:CZ region code: (Natural Earth letter code, name)
    "10": ("PR", "Prague"),
    "20": ("ST", "Central Bohemia"),
    "31": ("JC", "South Bohemia"),
    "32": ("PL", "Plzeň"),
    "41": ("KA", "Karlovy Vary"),
    "42": ("US", "Ústí nad Labem"),
    "51": ("LI", "Liberec"),
    "52": ("KR", "Hradec Králové"),
    "53": ("PA", "Pardubice"),
    "63": ("VY", "Vysočina"),
    "64": ("JM", "South Moravia"),
    "71": ("OL", "Olomouc"),
    "72": ("ZL", "Zlín"),
    "80": ("MO", "Moravia-Silesia"),
}

COUNTRIES = {
    "TR": ({c: (c, n) for c, n in TR.items()}, lambda c: "Province"),
    "SE": ({c: (c, n) for c, n in SE.items()}, lambda c: "County"),
    "CN": (
        {c: (c, n) for c, n in CN.items()},
        lambda c: "Municipality"
        if c in CN_MUNICIPALITIES
        else "Autonomous Region"
        if c in CN_AUTONOMOUS_REGIONS
        else "Province",
    ),
    "IN": (
        {c: (c, n) for c, n in IN.items()},
        lambda c: "Union Territory" if c in IN_UNION_TERRITORIES else "State",
    ),
    "PL": (PL, lambda c: "Voivodeship"),
    "CZ": (CZ, lambda c: "Region"),
}
# Natural Earth features folded into a subdivision: the Paracel Islands are administered by Hainan.
FOLD_INTO = {"CN-X01~": "CN-HI"}


def read_natural_earth(path):
    reader = shapefile.Reader(str(path), encoding="utf-8")
    by_country = {}
    for sr in reader.iterShapeRecords():
        rec = sr.record.as_dict()
        code = FOLD_INTO.get(rec["iso_3166_2"], rec["iso_3166_2"])
        geom = shape(sr.shape.__geo_interface__)
        parts = by_country.setdefault(rec["iso_a2"], {})
        parts[code] = unary_union([parts[code], geom]) if code in parts else geom
    return by_country


def indonesia(ne_provinces, adm2_path):
    regencies = json.loads(Path(adm2_path).read_text())["features"]
    override = {
        name: code for code, names in ID_NEW_PROVINCES.items() for name in names
    }
    found = set()
    members = {}
    for f in regencies:
        name = f["properties"]["shapeName"]
        geom = shape(f["geometry"]).buffer(0)
        if name in override:
            code = override[name]
            found.add(name)
        else:
            point = geom.representative_point()
            hits = [c for c, g in ne_provinces.items() if g.contains(point)]
            if not hits:
                hits = [
                    min(ne_provinces, key=lambda c: ne_provinces[c].distance(point))
                ]
            code = hits[0].split("-")[1]
        members.setdefault(code, []).append(geom)
    if missing := sorted(set(override) - found):
        raise SystemExit(f"IDN regencies not found: {missing}")
    if set(members) != set(ID):
        raise SystemExit(f"IDN provinces mismatch: {sorted(set(members) ^ set(ID))}")
    return {c: ((c, ID[c]), unary_union(g)) for c, g in members.items()}


def round_coords(obj, places=4):
    if isinstance(obj, (list, tuple)):
        if obj and isinstance(obj[0], (int, float)):
            return [round(obj[0], places), round(obj[1], places)]
        return [round_coords(o, places) for o in obj]
    return obj


def ring_ok(ring):
    return len(ring) >= 4 and ring[0] == ring[-1]


def to_geometry(geom):
    """Polygon/MultiPolygon with closed rings of >= 4 points after rounding."""
    polys = [geom] if geom.geom_type == "Polygon" else list(getattr(geom, "geoms", []))
    out = []
    for p in polys:
        if p.geom_type != "Polygon" or p.is_empty:
            continue
        rings = round_coords(mapping(p)["coordinates"])
        rings = [r for r in rings if ring_ok(r)]
        if rings and ring_ok(rings[0]) and len(rings[0]) >= 4:
            out.append(rings)
    if len(out) == 1:
        return {"type": "Polygon", "coordinates": out[0]}
    return {"type": "MultiPolygon", "coordinates": out}


_country_outlines = {}


def country_outline(cc):
    return country_outlines()[cc]


def country_outlines():
    if not _country_outlines:
        data = json.loads((GEO_DIR / "countries.geojson").read_text(encoding="utf-8"))
        for feature in data["features"]:
            code = feature["properties"].get("iso_code")
            _country_outlines[code] = shapely.set_precision(
                shape(feature["geometry"]).buffer(0), GRID
            )
    return _country_outlines


def split_by_nearest(gap, simplified):
    """Split a gap polygon among the subdivisions it borders, each part going to its nearest one."""
    minx, miny, maxx, maxy = gap.bounds
    window = shapely.box(minx - 0.5, miny - 0.5, maxx + 0.5, maxy + 0.5)
    near = {c: g for c, g in simplified.items() if g.intersects(window)}
    if len(near) > 1 and max(maxx - minx, maxy - miny) < 0.2:
        # Small slivers between neighbours: the nearest one is good enough.
        near = {min(near, key=lambda c: near[c].distance(gap)): None}
    if not near:
        near = {min(simplified, key=lambda c: simplified[c].distance(gap)): None}
    if len(near) == 1:
        return {next(iter(near)): gap}
    zone = gap.buffer(0.05)
    labels = {}
    for code, geom in near.items():
        local = geom.intersection(zone.buffer(0.01))
        polygons = [
            g
            for g in shapely.get_parts(local)
            if g.geom_type == "Polygon" and not g.is_empty
        ]
        if not polygons:
            continue
        outline = shapely.boundary(shapely.multipolygons(polygons))
        edge = shapely.segmentize(outline, 0.01).intersection(zone)
        for xy in shapely.get_coordinates(edge):
            labels.setdefault((round(xy[0], 6), round(xy[1], 6)), code)
    if len(set(labels.values())) < 2:
        code = min(near, key=lambda c: near[c].distance(gap))
        return {code: gap}
    points = shapely.points(list(labels))
    cells = shapely.voronoi_polygons(
        shapely.multipoints(points), extend_to=zone.envelope
    )
    tree = shapely.STRtree(points)
    parts = {}
    for cell in cells.geoms:
        hit = tree.query(cell, predicate="contains")
        if len(hit) == 0:
            continue
        xy = shapely.get_coordinates(points[hit[0]])[0]
        code = labels[(round(xy[0], 6), round(xy[1], 6))]
        parts.setdefault(code, []).append(cell)
    out = {}
    for code, group in parts.items():
        piece = gap.intersection(unary_union(group))
        if not piece.is_empty and piece.area > 0:
            out[code] = piece
    return out


def fill_gaps(cc, geoms, tolerance=None):
    """Give land inside the country outline but outside every subdivision to its nearest one.

    The country outline comes from a different source, so border towns (e.g. Mengmao on the
    Myanmar border) can fall inside the country but outside every subdivision.
    """
    placed = unary_union(list(geoms.values()))
    gaps = country_outline(cc).difference(placed)
    territories = [country_outline(t) for t in SEPARATE_TERRITORIES.get(cc, [])]
    if territories:
        # The coarse outline can swallow territories tracked separately.
        gaps = gaps.difference(unary_union(territories))
    for gap in getattr(gaps, "geoms", [gaps]):
        if gap.geom_type != "Polygon" or gap.area < 1e-8:
            continue
        if tolerance is None:
            parts = split_by_nearest(gap, geoms)
        else:
            # Post-simplification slivers are at most a few tolerances wide: nearest is enough.
            parts = {min(geoms, key=lambda c: geoms[c].distance(gap)): gap}
        for code, piece in parts.items():
            geoms[code] = shapely.set_precision(geoms[code].union(piece), GRID)


def encode(cc, features, tolerance, min_area):
    simplified = {}
    for code, (_, _, geom) in features.items():
        if geom.area < SMALL_SUBDIVISION_AREA:
            # Island and enclave subdivisions (Lakshadweep, Puducherry, Daman and Diu) keep every
            # polygon at a finer tolerance so their capitals and enclaves stay matchable.
            simple = geom.simplify(min(tolerance, 0.001), preserve_topology=True)
        else:
            simple = geom.simplify(tolerance, preserve_topology=True)
            if simple.geom_type == "MultiPolygon":
                keep = [p for p in simple.geoms if p.area >= min_area]
                if not keep:
                    keep = [max(simple.geoms, key=lambda p: p.area)]
                simple = unary_union(keep)
        simplified[code] = shapely.set_precision(simple, GRID)
    # Each feature is simplified on its own, so neighbours can overlap along shared borders.
    # Subtract already-placed features (smallest first) so every point maps to one subdivision.
    placed = None
    for code in sorted(simplified, key=lambda c: features[c][2].area):
        geom = simplified[code]
        if placed is not None:
            geom = shapely.set_precision(geom.difference(placed), GRID)
            if geom.geom_type == "GeometryCollection":
                geom = unary_union(
                    [
                        g
                        for g in geom.geoms
                        if g.geom_type in ("Polygon", "MultiPolygon")
                    ]
                )
            if geom.geom_type == "MultiPolygon":
                geom = unary_union([p for p in geom.geoms if p.area >= 1e-7])
        simplified[code] = geom
        placed = simplified[code] if placed is None else placed.union(simplified[code])
    fill_gaps(cc, simplified, tolerance)
    out = []
    for code, ((_, name), kind, _) in sorted(features.items()):
        out.append(
            {
                "type": "Feature",
                "properties": {
                    "state_code": f"{cc}-{code}",
                    "name": name,
                    "country_code": cc,
                    "type": kind,
                },
                "geometry": to_geometry(simplified[code]),
            }
        )
    return json.dumps(
        {"type": "FeatureCollection", "features": out},
        ensure_ascii=False,
        separators=(",", ":"),
    )


def write(cc, features):
    # Fill large source-level gaps first (split between neighbours), then only the slivers that
    # simplification opens are filled per tolerance in encode().
    geoms = {code: geom for code, (_, _, geom) in features.items()}
    fill_gaps(cc, geoms)
    features = {
        code: (meta, kind, geoms[code]) for code, (meta, kind, _) in features.items()
    }
    tolerance, min_area = 0.002, 0.0005
    while True:
        text = encode(cc, features, tolerance, min_area)
        if len(text.encode()) <= MAX_BYTES_BY_COUNTRY.get(cc, MAX_BYTES):
            break
        tolerance *= 1.25
        if tolerance > 0.1:
            raise SystemExit(
                f"{cc}: cannot fit {MAX_BYTES_BY_COUNTRY.get(cc, MAX_BYTES)} bytes"
            )
        # Cap the island cutoff so inhabited islands (e.g. Lembeh, North Sulawesi) survive.
        min_area = min(min_area * 1.25, MAX_MIN_AREA)
    path = GEO_DIR / f"{cc}_states.geojson"
    path.write_text(text + "\n", encoding="utf-8")
    print(
        f"{path.name}: {len(features)} features, {len(text.encode()) // 1024} KB, tolerance {tolerance:.4f}"
    )


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "--ne", required=True, help="ne_10m_admin_1_states_provinces.shp"
    )
    parser.add_argument(
        "--idn-adm2", required=True, help="geoBoundaries IDN ADM2 GeoJSON"
    )
    args = parser.parse_args()
    ne = read_natural_earth(args.ne)
    for cc, (codes, kind) in COUNTRIES.items():
        source = ne[cc]
        features = {}
        for code, (ne_code, name) in codes.items():
            geom = source.pop(f"{cc}-{ne_code}")
            features[code] = ((code, name), kind(code), geom)
        if source:
            raise SystemExit(f"{cc}: unmapped Natural Earth features {sorted(source)}")
        write(cc, features)
    write(
        "ID",
        {
            c: (n, "Province", g)
            for c, (n, g) in indonesia(ne["ID"], args.idn_adm2).items()
        },
    )


if __name__ == "__main__":
    main()
