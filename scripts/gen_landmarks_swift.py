#!/usr/bin/env python3
"""Generate ios/Footprint/Map/LandmarkCatalog.swift from landmarks_catalog.py.

The dataset is data, not code: to add landmarks, edit landmarks_catalog.py and
re-run this script. It validates the dataset first and refuses to emit Swift
when a hard check fails:

  hard: duplicate or malformed ids, coordinate ranges, style must be a
        Landmark.Style case (parsed from TimelinePlayback.swift), country
        codes, every country mapped to a display section below, and a landmark
        whose named city IS in world_cities.json must sit within 60 km of it.
  soft: a distinctive name match in world_landmarks.json farther than 25 km
        is reported (large areal sites legitimately differ from the open-data
        centroid; known cases are allowlisted with reasons below), as is the
        count of entries no reference could check.

The final arbiter of geocode validity is the app's own test
TimelinePlaybackTests.testLandmarkCatalogIsValid: it reverse-geocodes every
coordinate with the app's boundary matcher (3 km tolerance) and checks every
subdivision code against GeographicData. Entries the matcher cannot resolve
to their stated country (open-sea points, microstates the boundary data
merges into a neighbour) do not belong in the dataset.

One-time migration: if TimelinePlayback.swift still carries the inline
`static let catalog` block, it is replaced by a pointer comment. Idempotent.

Usage: python3 scripts/gen_landmarks_swift.py [--check]
"""
import json, math, re, sys, unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))
from landmarks_catalog import CATALOG, CAPITAL_CITY

SWIFT_SRC = ROOT / "ios/Footprint/Map/TimelinePlayback.swift"
SWIFT_OUT = ROOT / "ios/Footprint/Map/LandmarkCatalog.swift"
GEO = ROOT / "ios/Footprint/Resources/GeoData"

SECTION_ORDER = ["Russia", "Benelux", "France", "Germany & Alps", "Britain & Ireland",
                 "Italy", "Iberia", "Central & Eastern Europe", "Greece & Turkey",
                 "Nordics & Baltics", "Middle East & Africa", "Asia", "North America",
                 "Latin America", "Oceania"]
COUNTRY_SECTION = {}
for section, codes in {
    "Russia": "RU",
    "Benelux": "BE NL LU",
    "France": "FR MC",
    "Germany & Alps": "DE AT CH LI",
    "Britain & Ireland": "GB IE",
    "Italy": "IT SM VA",
    "Iberia": "ES PT AD",
    "Central & Eastern Europe": "CZ PL HU HR SK SI RO BG RS BA ME AL MK UA",
    "Greece & Turkey": "GR TR CY",
    "Nordics & Baltics": "DK SE NO FI IS LV EE LT",
    "Middle East & Africa": "EG MA DZ TN ZA TZ KE NA ET MG JO AE IL SA QA OM LB ZW ZM IR IQ SY",
    "Asia": "IN NP LK BT PK CN HK MO JP KR TW KH TH VN ID MY SG PH LA MM",
    "North America": "US CA",
    "Latin America": "MX GT PA CR HN BZ NI SV CU BR PE AR CL BO EC CO VE PY UY",
    "Oceania": "AU NZ FJ",
}.items():
    for code in codes.split():
        COUNTRY_SECTION[code] = section

# Name-match warnings that are understood and accepted (see stage-1 SUMMARY):
# areal features whose open-data point is a site/park centroid while the
# catalog point is the principal viewpoint, plus one bad open-data point.
NAME_MATCH_ALLOWLIST = {
    "mountrainier",    # world_landmarks.json point is Mount Rainier, Maryland (bad geocode)
    "glaciernp",       # ref point is Glacier Bay NP, Alaska; catalog is Glacier NP, Montana
    "torresdelpaine", "greatwall", "cradlemountain", "lakebaikal",
    "peritomoreno", "laketiticaca", "galapagos",
}
GENERIC = {'the', 'of', 'de', 'di', 'st', 'saint', 'san', 'national', 'park', 'old',
           'town', 'city', 'lake', 'mount', 'mt', 'grand', 'royal', 'falls', 'new',
           'great', 'fort', 'basin', 'canyon'}


def norm(s):
    s = unicodedata.normalize('NFKD', s or '')
    s = ''.join(c for c in s if not unicodedata.combining(c))
    s = re.sub(r'[^a-z0-9 ]', ' ', s.lower())
    return set(w for w in s.split() if len(w) > 2)


def hav(a, b, c, d):
    R = 6371.0
    p1, p2 = math.radians(a), math.radians(c)
    dp = math.radians(c - a)
    dl = math.radians(d - b)
    x = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * R * math.asin(math.sqrt(x))


def validate(entries):
    errors, warnings = [], []
    src = SWIFT_SRC.read_text()
    m = re.search(r'enum Style[^\{]*\{([^}]*)\}', src)
    # Swift lists several cases after one `case` keyword, comma-separated.
    styles = (set(t for t in re.split(r'[,\s]+', m.group(1).replace('case', ' ')) if t)
              if m else set())
    if not styles:
        errors.append("could not parse Landmark.Style cases from TimelinePlayback.swift")
    ids = [e[0] for e in entries]
    for i in set(ids):
        if ids.count(i) > 1:
            errors.append(f"duplicate id {i}")
    wl = json.loads((GEO / "world_landmarks.json").read_text())
    wc = json.loads((GEO / "world_cities.json").read_text())
    ref = {cc: [(norm(it['name']) - GENERIC, it['name'], it['lat'], it['lng']) for it in v]
           for cc, v in wl.items()}
    cities = {cc: [(norm(it['name']), float(it['lat']), float(it['lng'])) for it in v]
              for cc, v in wc.items()}
    unchecked = 0
    for (i, name, cc, sd, city, la, ln, style) in entries:
        if not re.fullmatch(r'[a-z0-9]+', i):
            errors.append(f"bad id {i}")
        if not (-90 <= la <= 90 and -180 <= ln <= 180):
            errors.append(f"coordinate range {i}")
        if style not in styles:
            errors.append(f"{i}: style '{style}' is not a Landmark.Style case")
        if not re.fullmatch(r'[A-Z]{2}', cc or ''):
            errors.append(f"{i}: bad country code {cc}")
        if cc not in COUNTRY_SECTION:
            errors.append(f"{i}: country {cc} has no display section in gen_landmarks_swift.py")
        checked = False
        toks = norm(name) - GENERIC
        best = None
        for (t, rname, rla, rln) in ref.get(cc, []):
            if toks and t and (toks & t) and len(toks & t) / len(toks | t) >= 0.5:
                d = hav(la, ln, rla, rln)
                if best is None or d < best[0]:
                    best = (d, rname)
        if best:
            checked = True
            if best[0] > 25 and i not in NAME_MATCH_ALLOWLIST:
                warnings.append(f"{i}: {best[0]:.0f} km from reference '{best[1]}'")
        if city:
            for (t, cla, cln) in cities.get(cc, []):
                if t == norm(city):
                    checked = True
                    d = hav(la, ln, cla, cln)
                    if d > 60:
                        errors.append(f"{i}: {d:.0f} km from its named city {city}")
                    break
            else:
                nd = min((hav(la, ln, cla, cln) for (_, cla, cln) in cities.get(cc, [])),
                         default=1e9)
                if nd <= 40:
                    checked = True
        if not city and not checked:
            nd = min((hav(la, ln, rla, rln) for (_, _, rla, rln) in ref.get(cc, [])),
                     default=1e9)
            if nd <= 150:
                checked = True
        if not checked:
            unchecked += 1
    return errors, warnings, unchecked


def swift_escape(s):
    return s.replace('\\', '\\\\').replace('\"', '\\"')


def swift_entry(e):
    (i, name, cc, sd, city, la, ln, style) = e
    name = swift_escape(name)
    city = swift_escape(city) if city else city
    sd_s = 'nil' if sd is None else f'"{sd}"'
    city_s = f', city: "{city}"' if city else ''
    capital_s = ', capital: true' if city and CAPITAL_CITY.get(cc) == city else ''
    return (f'        Landmark("{i}", "{name}", "{cc}", {sd_s}, '
            f'{la:.4f}, {ln:.4f}, .{style}{city_s}{capital_s}),')


def generate(entries):
    by_section = {s: [] for s in SECTION_ORDER}
    for e in entries:
        by_section[COUNTRY_SECTION[e[2]]].append(e)
    tiers = {'city': 0, 'subdivision': 0, 'country': 0}
    for e in entries:
        tiers['city' if e[4] else ('subdivision' if e[3] else 'country')] += 1
    out = []
    out.append('// GENERATED FILE: do not edit by hand.')
    out.append('// Source of truth: scripts/landmarks_catalog.py')
    out.append('// Regenerate with: python3 scripts/gen_landmarks_swift.py')
    out.append('//')
    out.append(f'// The playback landmark catalog: {len(entries)} landmarks '
               f'({tiers["city"]} city tier, {tiers["subdivision"]} subdivision, '
               f'{tiers["country"]} country),')
    out.append('// stage 2 of the expansion toward 1000+ (owner, 2026-11-28). Growing the')
    out.append('// catalog is a data task: edit the Python dataset, re-run the generator')
    out.append('// (it geocode-validates against the bundled GeoData), commit both files.')
    out.append('')
    out.append('private enum LandmarkCatalogData {')
    out.append('    static let all: [Landmark] = [')
    for section in SECTION_ORDER:
        group = by_section[section]
        if not group:
            continue
        out.append(f'        // {section}')
        out.extend(swift_entry(e) for e in group)
    out.append('    ]')
    out.append('}')
    out.append('')
    out.append('extension Landmark {')
    out.append('    /// Every landmark the playback can show (see LandmarkCatalogData above;')
    out.append('    /// the dataset and its provenance live in scripts/landmarks_catalog.py).')
    out.append('    static var catalog: [Landmark] { LandmarkCatalogData.all }')
    out.append('}')
    return '\n'.join(out) + '\n'


def migrate_inline_catalog():
    src = SWIFT_SRC.read_text()
    new, n = re.subn(r'    static let catalog: \[Landmark\] = \[.*?\n    \]\n',
                     '    // The catalog lives in LandmarkCatalog.swift, generated from\n'
                     '    // scripts/landmarks_catalog.py (edit the dataset, not the Swift).\n',
                     src, flags=re.S)
    if n:
        SWIFT_SRC.write_text(new)
        print(f"migrated: removed inline catalog from {SWIFT_SRC.name}")
    return n


def main():
    entries = CATALOG
    errors, warnings, unchecked = validate(entries)
    tiers = {'city': 0, 'subdivision': 0, 'country': 0}
    for e in entries:
        tiers['city' if e[4] else ('subdivision' if e[3] else 'country')] += 1
    print(f"dataset: {len(entries)} landmarks, tiers {tiers}, "
          f"{len(set(e[2] for e in entries))} countries, {unchecked} without a reference check")
    for w in warnings:
        print(f"  warning: {w}")
    if errors:
        for e in errors:
            print(f"  ERROR: {e}")
        sys.exit(1)
    if '--check' in sys.argv:
        print("check OK, no files written")
        return
    SWIFT_OUT.write_text(generate(entries))
    print(f"wrote {SWIFT_OUT.relative_to(ROOT)}")
    migrate_inline_catalog()


if __name__ == '__main__':
    main()
