#!/usr/bin/env python3
"""The Footprint playback landmark dataset: the single source of truth for
`Landmark.catalog`.

Edit THIS file to add or move a landmark, then regenerate the Swift catalog:

    python3 scripts/gen_landmarks_swift.py

and commit both files. The generator validates every entry (unique ids,
coordinate ranges, style names, and geocode cross-checks against the bundled
Resources/GeoData/world_landmarks.json and world_cities.json) and refuses to
emit Swift for a dataset that fails its hard checks.

Entry: (id, name, countryCode, subdivisionCode, city, latitude, longitude, style)
- id: stable lowercase identifier, never reused or renamed (tests and saved
  data may key on it).
- subdivisionCode / city: display tier is derived (city > subdivision >
  country). Give a city for a city sight; a subdivision for a regional sight;
  neither for a country-level sight. Country tier is what far zoom shows, so
  keep it sparse (stage 1: 95 of 390).
- style: one of Landmark.Style (the icon the map draws).

Provenance: the first 79 entries are the hand-curated set that shipped in
build 2026112815 (round 3/4). The rest are stage 1 of the expansion toward
the owner's 1000+ end goal (2026-11-28), coordinates cross-checked against
the bundled open-data files and, for a sample, against published GPS
references (see the stage-1 SUMMARY).
"""

CATALOG = [
    ("eiffel", "Eiffel Tower", "FR", None, "Paris", 48.8584, 2.2945, "latticeTower"),  # shipped <= 2815
    ("montsaintmichel", "Mont Saint-Michel", "FR", None, None, 48.6361, -1.5115, "spire"),  # shipped <= 2815
    ("kinderdijk", "Kinderdijk Windmills", "NL", None, None, 51.8838, 4.6394, "windmill"),  # shipped <= 2815
    ("atomium", "Atomium", "BE", None, "Brussels", 50.8949, 4.3415, "atomium"),  # shipped <= 2815
    ("bigben", "Big Ben", "GB", None, "London", 51.5007, -0.1246, "clockTower"),  # shipped <= 2815
    ("edinburghcastle", "Edinburgh Castle", "GB", None, "Edinburgh", 55.9486, -3.1999, "temple"),  # shipped <= 2815
    ("cliffsofmoher", "Cliffs of Moher", "IE", None, None, 52.9362, -9.4708, "peak"),  # shipped <= 2815
    ("belem", "Belém Tower", "PT", None, None, 38.6916, -9.2160, "spire"),  # shipped <= 2815
    ("sagrada", "Sagrada Família", "ES", None, "Barcelona", 41.4036, 2.1744, "spire"),  # shipped <= 2815
    ("alhambra", "Alhambra", "ES", None, "Granada", 37.1760, -3.5881, "temple"),  # shipped <= 2815
    ("colosseum", "Colosseum", "IT", None, "Rome", 41.8902, 12.4922, "arena"),  # shipped <= 2815
    ("leaningtower", "Leaning Tower of Pisa", "IT", None, "Pisa", 43.7230, 10.3966, "spire"),  # shipped <= 2815
    ("rialto", "Rialto Bridge", "IT", None, "Venice", 45.4379, 12.3359, "bridge"),  # shipped <= 2815
    ("brandenburg", "Brandenburg Gate", "DE", None, "Berlin", 52.5163, 13.3777, "gate"),  # shipped <= 2815
    ("neuschwanstein", "Neuschwanstein Castle", "DE", "BY", None, 47.5576, 10.7498, "dome"),  # shipped <= 2815
    ("stephansdom", "St Stephen's Cathedral", "AT", None, None, 48.2085, 16.3731, "spire"),  # shipped <= 2815
    ("hallstatt", "Hallstatt", "AT", None, None, 47.5622, 13.6493, "peak"),  # shipped <= 2815
    ("matterhorn", "Matterhorn", "CH", None, None, 45.9817, 7.6778, "peak"),  # shipped <= 2815
    ("wawel", "Wawel Castle", "PL", None, None, 50.0540, 19.9354, "dome"),  # shipped <= 2815
    ("charlesbridge", "Charles Bridge", "CZ", None, None, 50.0865, 14.4114, "bridge"),  # shipped <= 2815
    ("parliamentbudapest", "Hungarian Parliament", "HU", None, None, 47.5069, 19.0456, "dome"),  # shipped <= 2815
    ("dubrovnik", "Dubrovnik Old Town", "HR", None, None, 42.6407, 18.1100, "wall"),  # shipped <= 2815
    ("parthenon", "Parthenon", "GR", None, "Athens", 37.9715, 23.7267, "temple"),  # shipped <= 2815
    ("santorini", "Santorini", "GR", None, "Oia", 36.4618, 25.3753, "dome"),  # shipped <= 2815
    ("littlemermaid", "The Little Mermaid", "DK", None, None, 55.6929, 12.5993, "statue"),  # shipped <= 2815
    ("stockholmstadshus", "Stockholm City Hall", "SE", None, None, 59.3275, 18.0550, "spire"),  # shipped <= 2815
    ("helsinkicathedral", "Helsinki Cathedral", "FI", None, None, 60.1704, 24.9522, "dome"),  # shipped <= 2815
    ("geiranger", "Geirangerfjord", "NO", None, None, 62.0950, 7.0050, "peak"),  # shipped <= 2815
    ("kirkjufell", "Kirkjufell", "IS", None, None, 64.9417, -23.3069, "peak"),  # shipped <= 2815
    ("stbasil", "St Basil's Cathedral", "RU", None, "Moscow", 55.7525, 37.6231, "dome"),  # shipped <= 2815
    ("hagiasophia", "Hagia Sophia", "TR", None, "Istanbul", 41.0086, 28.9802, "dome"),  # shipped <= 2815
    ("washingtonmonument", "Washington Monument", "US", None, None, 38.8895, -77.0353, "spire"),  # shipped <= 2815
    ("liberty", "Statue of Liberty", "US", "NY", "New York", 40.6892, -74.0445, "statue"),  # shipped <= 2815
    ("goldengate", "Golden Gate Bridge", "US", "CA", "San Francisco", 37.8080, -122.4750, "bridge"),  # shipped <= 2815
    ("gatewayarch", "Gateway Arch", "US", "MO", "St. Louis", 38.6247, -90.1848, "gate"),  # shipped <= 2815
    ("spaceneedle", "Space Needle", "US", "WA", "Seattle", 47.6205, -122.3493, "spire"),  # shipped <= 2815
    ("cloudgate", "Cloud Gate", "US", "IL", "Chicago", 41.8827, -87.6233, "dome"),  # shipped <= 2815
    ("vegassign", "Welcome to Las Vegas Sign", "US", "NV", "Las Vegas", 36.0820, -115.1728, "gate"),  # shipped <= 2815
    ("grandcanyon", "Grand Canyon", "US", "AZ", None, 36.1069, -112.1129, "peak"),  # shipped <= 2815
    ("rushmore", "Mount Rushmore", "US", "SD", None, 43.8791, -103.4591, "peak"),  # shipped <= 2815
    ("yellowstone", "Old Faithful", "US", "WY", None, 44.4605, -110.8281, "peak"),  # shipped <= 2815
    ("denali", "Denali", "US", "AK", None, 63.0695, -151.0070, "peak"),  # shipped <= 2815
    ("diamondhead", "Diamond Head", "US", "HI", None, 21.2610, -157.8030, "peak"),  # shipped <= 2815
    ("cntower", "CN Tower", "CA", "ON", "Toronto", 43.6426, -79.3871, "spire"),  # shipped <= 2815
    ("niagara", "Niagara Falls", "CA", "ON", None, 43.0896, -79.0849, "sails"),  # shipped <= 2815
    ("whistler", "Whistler", "CA", "BC", None, 50.1163, -122.9574, "peak"),  # shipped <= 2815
    ("lakelouise", "Lake Louise", "CA", "AB", None, 51.4254, -116.1773, "peak"),  # shipped <= 2815
    ("chichenitza", "Chichén Itzá", "MX", "YUC", None, 20.6843, -88.5678, "pyramid"),  # shipped <= 2815
    ("angel", "Ángel de la Independencia", "MX", None, "Mexico City", 19.4270, -99.1677, "statue"),  # shipped <= 2815
    ("christ", "Christ the Redeemer", "BR", "RJ", "Rio de Janeiro", -22.9519, -43.2105, "statue"),  # shipped <= 2815
    ("machupicchu", "Machu Picchu", "PE", None, None, -13.1631, -72.5450, "peak"),  # shipped <= 2815
    ("obelisco", "Obelisco", "AR", None, None, -34.6037, -58.3816, "spire"),  # shipped <= 2815
    ("iguazu", "Iguazú Falls", "AR", None, "Puerto Iguazú", -25.6953, -54.4367, "peak"),  # shipped <= 2815
    ("torresdelpaine", "Torres del Paine", "CL", None, None, -50.9423, -72.9489, "peak"),  # shipped <= 2815
    ("giza", "Pyramids of Giza", "EG", None, "Giza", 29.9792, 31.1342, "pyramid"),  # shipped <= 2815
    ("tablemountain", "Table Mountain", "ZA", None, None, -33.9628, 18.4098, "peak"),  # shipped <= 2815
    ("kilimanjaro", "Kilimanjaro", "TZ", None, None, -3.0674, 37.3556, "peak"),  # shipped <= 2815
    ("mountkenya", "Mount Kenya", "KE", None, None, -0.1521, 37.3084, "peak"),  # shipped <= 2815
    ("petra", "Petra", "JO", None, None, 30.3285, 35.4444, "temple"),  # shipped <= 2815
    ("burj", "Burj Khalifa", "AE", None, "Dubai", 25.1972, 55.2744, "spire"),  # shipped <= 2815
    ("tajmahal", "Taj Mahal", "IN", None, "Agra", 27.1751, 78.0421, "dome"),  # shipped <= 2815
    ("greatwall", "Great Wall", "CN", None, None, 40.4319, 116.5704, "wall"),  # shipped <= 2815
    ("fuji", "Mount Fuji", "JP", None, None, 35.3606, 138.7274, "peak"),  # shipped <= 2815
    ("fushimiinari", "Fushimi Inari Shrine", "JP", None, "Kyoto", 34.9671, 135.7727, "gate"),  # shipped <= 2815
    ("sensoji", "Sensō-ji", "JP", None, "Tokyo", 35.7148, 139.7967, "pagoda"),  # shipped <= 2815
    ("itsukushima", "Itsukushima Shrine", "JP", None, "Hatsukaichi", 34.2955, 132.3193, "gate"),  # shipped <= 2815
    ("gyeongbokgung", "Gyeongbokgung", "KR", None, "Seoul", 37.5796, 126.9770, "pagoda"),  # shipped <= 2815
    ("taipei101", "Taipei 101", "TW", None, "Taipei", 25.0340, 121.5645, "pagoda"),  # shipped <= 2815
    ("angkor", "Angkor Wat", "KH", None, None, 13.4125, 103.8670, "pagoda"),  # shipped <= 2815
    ("grandpalace", "Grand Palace", "TH", None, "Bangkok", 13.7500, 100.4913, "pagoda"),  # shipped <= 2815
    ("halongbay", "Ha Long Bay", "VN", None, None, 20.9513, 107.0766, "peak"),  # shipped <= 2815
    ("borobudur", "Borobudur", "ID", None, None, -7.6079, 110.2038, "pagoda"),  # shipped <= 2815
    ("petronas", "Petronas Towers", "MY", None, "Kuala Lumpur", 3.1579, 101.7116, "spire"),  # shipped <= 2815
    ("marinabaysands", "Marina Bay Sands", "SG", None, "Singapore", 1.2836, 103.8607, "sails"),  # shipped <= 2815
    ("chocolatehills", "Chocolate Hills", "PH", None, None, 9.8300, 124.1700, "peak"),  # shipped <= 2815
    ("operahouse", "Sydney Opera House", "AU", "NSW", "Sydney", -33.8568, 151.2153, "sails"),  # shipped <= 2815
    ("twelveapostles", "Twelve Apostles", "AU", "VIC", None, -38.6619, 143.1051, "peak"),  # shipped <= 2815
    ("cradlemountain", "Cradle Mountain", "AU", "TAS", None, -41.6848, 145.9514, "peak"),  # shipped <= 2815
    ("milfordsound", "Milford Sound", "NZ", None, None, -44.6414, 167.8974, "peak"),  # shipped <= 2815
    ("hermitage", "Hermitage & Winter Palace", "RU", None, "Saint Petersburg", 59.9398, 30.3146, "temple"),
    ("palacesquare", "Palace Square", "RU", None, "Saint Petersburg", 59.9389, 30.3155, "gate"),
    ("spilledblood", "Church of the Savior on Spilled Blood", "RU", None, "Saint Petersburg", 59.9401, 30.3289, "dome"),
    ("stisaacs", "St Isaac's Cathedral", "RU", None, "Saint Petersburg", 59.9339, 30.3064, "dome"),
    ("kazancathedral", "Kazan Cathedral", "RU", None, "Saint Petersburg", 59.9314, 30.3287, "dome"),
    ("peterandpaul", "Peter and Paul Fortress", "RU", None, "Saint Petersburg", 59.9500, 30.3167, "spire"),
    ("peterhof", "Peterhof Palace", "RU", None, "Peterhof", 59.8860, 29.9086, "temple"),
    ("catherinepalace", "Catherine Palace", "RU", None, "Pushkin", 59.7159, 30.3959, "temple"),
    ("kremlin", "Moscow Kremlin", "RU", None, "Moscow", 55.7517, 37.6178, "wall"),
    ("redsquare", "Red Square", "RU", None, "Moscow", 55.7539, 37.6208, "gate"),
    ("bolshoi", "Bolshoi Theatre", "RU", None, "Moscow", 55.7601, 37.6186, "temple"),
    ("gum", "GUM", "RU", None, "Moscow", 55.7547, 37.6214, "dome"),
    ("christthesaviour", "Cathedral of Christ the Saviour", "RU", None, "Moscow", 55.7446, 37.6055, "dome"),
    ("moscowstateuniversity", "Moscow State University", "RU", None, "Moscow", 55.7039, 37.5306, "spire"),
    ("ostankino", "Ostankino Tower", "RU", None, "Moscow", 55.8197, 37.6117, "spire"),
    ("novodevichy", "Novodevichy Convent", "RU", None, "Moscow", 55.7264, 37.5564, "dome"),
    ("kazankremlin", "Kazan Kremlin", "RU", None, "Kazan", 55.7989, 49.1078, "wall"),
    ("lakebaikal", "Lake Baikal", "RU", None, None, 53.5587, 108.1650, "peak"),
    ("elbrus", "Mount Elbrus", "RU", None, None, 43.3550, 42.4392, "peak"),
    ("grandplace", "Grand-Place", "BE", None, "Brussels", 50.8467, 4.3525, "gate"),
    ("mannekenpis", "Manneken Pis", "BE", None, "Brussels", 50.8450, 4.3500, "statue"),
    ("brugesbelfry", "Belfry of Bruges", "BE", None, "Bruges", 51.2081, 3.2248, "clockTower"),
    ("gravensteen", "Gravensteen", "BE", None, "Ghent", 51.0572, 3.7207, "wall"),
    ("antwerpcathedral", "Cathedral of Our Lady", "BE", None, "Antwerp", 51.2203, 4.4015, "spire"),
    ("dinantcitadel", "Citadel of Dinant", "BE", None, "Dinant", 50.2617, 4.9133, "wall"),
    ("rijksmuseum", "Rijksmuseum", "NL", None, "Amsterdam", 52.3600, 4.8852, "temple"),
    ("zaanseschans", "Zaanse Schans", "NL", None, "Zaandam", 52.4730, 4.8166, "windmill"),
    ("domtoren", "Dom Tower", "NL", None, "Utrecht", 52.0907, 5.1213, "clockTower"),
    ("erasmusbridge", "Erasmus Bridge", "NL", None, "Rotterdam", 51.9090, 4.4870, "bridge"),
    ("giethoorn", "Giethoorn", "NL", None, "Giethoorn", 52.7400, 6.0780, "bridge"),
    ("keukenhof", "Keukenhof", "NL", None, "Lisse", 52.2719, 4.5463, "windmill"),
    ("arcdetriomphe", "Arc de Triomphe", "FR", None, "Paris", 48.8738, 2.2950, "gate"),
    ("sacrecoeur", "Sacré-Cœur", "FR", None, "Paris", 48.8867, 2.3431, "dome"),
    ("notredame", "Notre-Dame de Paris", "FR", None, "Paris", 48.8530, 2.3499, "spire"),
    ("louvre", "Louvre Pyramid", "FR", None, "Paris", 48.8611, 2.3364, "pyramid"),
    ("pantheonparis", "Panthéon", "FR", None, "Paris", 48.8462, 2.3464, "dome"),
    ("versailles", "Palace of Versailles", "FR", None, "Versailles", 48.8049, 2.1204, "temple"),
    ("chambord", "Château de Chambord", "FR", None, None, 47.6160, 1.5170, "dome"),
    ("chenonceau", "Château de Chenonceau", "FR", None, None, 47.3249, 1.0703, "bridge"),
    ("pontdugard", "Pont du Gard", "FR", None, None, 43.9473, 4.5350, "bridge"),
    ("carcassonne", "Cité de Carcassonne", "FR", None, None, 43.2064, 2.3640, "wall"),
    ("dunedupilat", "Dune du Pilat", "FR", None, None, 44.5894, -1.2139, "peak"),
    ("etretat", "Étretat Cliffs", "FR", None, None, 49.7075, 0.2033, "peak"),
    ("strasbourgcathedral", "Strasbourg Cathedral", "FR", None, "Strasbourg", 48.5818, 7.7507, "spire"),
    ("montblanc", "Mont Blanc", "FR", None, None, 45.8326, 6.8652, "peak"),
    ("montecarlo", "Monte Carlo Casino", "FR", None, "Monte Carlo", 43.7391, 7.4280, "temple"),
    ("reichstag", "Reichstag", "DE", None, "Berlin", 52.5186, 13.3762, "dome"),
    ("fernsehturm", "Berliner Fernsehturm", "DE", None, "Berlin", 52.5208, 13.4094, "spire"),
    ("marienplatz", "Marienplatz", "DE", "BY", "Munich", 48.1374, 11.5754, "clockTower"),
    ("colognecathedral", "Cologne Cathedral", "DE", None, "Cologne", 50.9413, 6.9583, "spire"),
    ("elbphilharmonie", "Elbphilharmonie", "DE", None, "Hamburg", 53.5413, 9.9841, "sails"),
    ("frauenkirche", "Dresden Frauenkirche", "DE", None, "Dresden", 51.0519, 13.7415, "dome"),
    ("heidelbergcastle", "Heidelberg Castle", "DE", None, "Heidelberg", 49.4106, 8.7153, "wall"),
    ("rothenburg", "Rothenburg ob der Tauber", "DE", None, "Rothenburg", 49.3803, 10.1867, "wall"),
    ("holstentor", "Holstentor", "DE", None, "Lübeck", 53.8662, 10.6796, "gate"),
    ("aachencathedral", "Aachen Cathedral", "DE", None, "Aachen", 50.7747, 6.0844, "dome"),
    ("zugspitze", "Zugspitze", "DE", "BY", None, 47.4212, 10.9853, "peak"),
    ("schoenbrunn", "Schönbrunn Palace", "AT", None, "Vienna", 48.1845, 16.3122, "temple"),
    ("hohensalzburg", "Hohensalzburg Fortress", "AT", None, "Salzburg", 47.7950, 13.0475, "wall"),
    ("goldenesdachl", "Goldenes Dachl", "AT", None, "Innsbruck", 47.2686, 11.3933, "gate"),
    ("melkabbey", "Melk Abbey", "AT", None, "Melk", 48.2284, 15.3318, "dome"),
    ("grossglockner", "Grossglockner", "AT", None, None, 47.0747, 12.6947, "peak"),
    ("zytglogge", "Zytglogge", "CH", None, "Bern", 46.9480, 7.4478, "clockTower"),
    ("kapellbruecke", "Chapel Bridge", "CH", None, "Lucerne", 47.0517, 8.3075, "bridge"),
    ("jungfraujoch", "Jungfraujoch", "CH", None, None, 46.5368, 7.9596, "peak"),
    ("jetdeau", "Jet d'Eau", "CH", None, "Geneva", 46.2074, 6.1559, "sails"),
    ("rhinefalls", "Rhine Falls", "CH", None, None, 47.6779, 8.6156, "peak"),
    ("chillon", "Château de Chillon", "CH", None, "Montreux", 46.4142, 6.9273, "wall"),
    ("toweroflondon", "Tower of London", "GB", None, "London", 51.5081, -0.0759, "wall"),
    ("towerbridge", "Tower Bridge", "GB", None, "London", 51.5055, -0.0754, "bridge"),
    ("londoneye", "London Eye", "GB", None, "London", 51.5033, -0.1196, "atomium"),
    ("stpauls", "St Paul's Cathedral", "GB", None, "London", 51.5138, -0.0984, "dome"),
    ("stonehenge", "Stonehenge", "GB", None, None, 51.1789, -1.8262, "gate"),
    ("romanbaths", "Roman Baths", "GB", None, "Bath", 51.3811, -2.3597, "temple"),
    ("yorkminster", "York Minster", "GB", None, "York", 53.9623, -1.0819, "spire"),
    ("kingscollege", "King's College Chapel", "GB", None, "Cambridge", 52.2043, 0.1164, "spire"),
    ("radcliffecamera", "Radcliffe Camera", "GB", None, "Oxford", 51.7535, -1.2540, "dome"),
    ("durhamcathedral", "Durham Cathedral", "GB", None, "Durham", 54.7733, -1.5764, "spire"),
    ("snowdon", "Snowdon", "GB", None, None, 52.9051, -4.0982, "peak"),
    ("giantscauseway", "Giant's Causeway", "GB", None, None, 55.2200, -6.5130, "peak"),
    ("blarneycastle", "Blarney Castle", "IE", None, "Blarney", 51.9293, -8.5708, "wall"),
    ("rockofcashel", "Rock of Cashel", "IE", None, None, 52.5200, -7.8906, "temple"),
    ("newgrange", "Newgrange", "IE", None, None, 53.6947, -6.4755, "dome"),
    ("stpeters", "St Peter's Basilica", "IT", None, "Rome", 41.9022, 12.4539, "dome"),
    ("pantheonrome", "Pantheon", "IT", None, "Rome", 41.8986, 12.4769, "dome"),
    ("trevifountain", "Trevi Fountain", "IT", None, "Rome", 41.9009, 12.4833, "statue"),
    ("stmarksbasilica", "St Mark's Basilica", "IT", None, "Venice", 45.4345, 12.3397, "dome"),
    ("florenceduomo", "Florence Cathedral", "IT", None, "Florence", 43.7731, 11.2560, "dome"),
    ("pontevecchio", "Ponte Vecchio", "IT", None, "Florence", 43.7680, 11.2531, "bridge"),
    ("milancathedral", "Milan Cathedral", "IT", None, "Milan", 45.4641, 9.1919, "spire"),
    ("veronaarena", "Verona Arena", "IT", None, "Verona", 45.4390, 10.9943, "arena"),
    ("pompeii", "Pompeii", "IT", None, "Pompei", 40.7462, 14.4989, "temple"),
    ("positano", "Positano", "IT", None, "Positano", 40.6281, 14.4850, "dome"),
    ("cinqueterre", "Cinque Terre", "IT", None, None, 44.1069, 9.7275, "peak"),
    ("lakecomo", "Lake Como", "IT", None, "Bellagio", 45.9877, 9.2618, "peak"),
    ("matera", "Matera", "IT", None, "Matera", 40.6644, 16.8697, "temple"),
    ("alberobello", "Alberobello", "IT", None, "Alberobello", 40.7864, 17.2400, "dome"),
    ("sangimignano", "San Gimignano", "IT", None, "San Gimignano", 43.4676, 11.0431, "spire"),
    ("assisi", "Basilica of Saint Francis", "IT", None, "Assisi", 43.0747, 12.6057, "temple"),
    ("etna", "Mount Etna", "IT", None, None, 37.7510, 14.9934, "peak"),
    ("parkguell", "Park Güell", "ES", None, "Barcelona", 41.4145, 2.1527, "gate"),
    ("casabatllo", "Casa Batlló", "ES", None, "Barcelona", 41.3917, 2.1649, "dome"),
    ("palacioreal", "Royal Palace of Madrid", "ES", None, "Madrid", 40.4179, -3.7143, "temple"),
    ("plazamayor", "Plaza Mayor", "ES", None, "Madrid", 40.4154, -3.7074, "gate"),
    ("mezquita", "Mosque-Cathedral of Córdoba", "ES", None, "Córdoba", 37.8790, -4.7794, "temple"),
    ("sevillecathedral", "Seville Cathedral", "ES", None, "Seville", 37.3860, -5.9925, "spire"),
    ("guggenheimbilbao", "Guggenheim Museum Bilbao", "ES", None, "Bilbao", 43.2687, -2.9340, "sails"),
    ("cityofarts", "City of Arts and Sciences", "ES", None, "Valencia", 39.4549, -0.3503, "sails"),
    ("santiagocathedral", "Santiago de Compostela Cathedral", "ES", None, "Santiago de Compostela", 42.8806, -8.5446, "spire"),
    ("segoviaaqueduct", "Aqueduct of Segovia", "ES", None, "Segovia", 40.9481, -4.1177, "bridge"),
    ("avilawalls", "Walls of Ávila", "ES", None, "Ávila", 40.6570, -4.7000, "wall"),
    ("toledocathedral", "Toledo Cathedral", "ES", None, "Toledo", 39.8571, -4.0234, "spire"),
    ("palmacathedral", "Palma Cathedral", "ES", None, "Palma", 39.5674, 2.6482, "spire"),
    ("teide", "Mount Teide", "ES", None, None, 28.2916, -16.6291, "peak"),
    ("jeronimos", "Jerónimos Monastery", "PT", None, "Lisbon", 38.6978, -9.2067, "temple"),
    ("saojorgecastle", "São Jorge Castle", "PT", None, "Lisbon", 38.7139, -9.1334, "wall"),
    ("penapalace", "Pena Palace", "PT", None, "Sintra", 38.7876, -9.3906, "dome"),
    ("domluisbridge", "Dom Luís I Bridge", "PT", None, "Porto", 41.1400, -8.6094, "bridge"),
    ("benagil", "Benagil Cave", "PT", None, None, 37.0872, -8.4422, "peak"),
    ("setecidades", "Sete Cidades", "PT", None, None, 37.8556, -25.7858, "peak"),
    ("praguecastle", "Prague Castle", "CZ", None, "Prague", 50.0903, 14.3994, "wall"),
    ("astronomicalclock", "Prague Astronomical Clock", "CZ", None, "Prague", 50.0875, 14.4213, "clockTower"),
    ("ceskykrumlov", "Český Krumlov", "CZ", None, "Český Krumlov", 49.0247, 14.3250, "wall"),
    ("krakowclothhall", "Kraków Cloth Hall", "PL", None, "Kraków", 50.0614, 19.9366, "gate"),
    ("warsawoldtown", "Warsaw Old Town", "PL", None, "Warsaw", 52.2479, 21.0153, "wall"),
    ("gdanskneptune", "Neptune's Fountain", "PL", None, "Gdańsk", 54.3489, 18.6535, "statue"),
    ("malborkcastle", "Malbork Castle", "PL", None, "Malbork", 54.0398, 19.0280, "wall"),
    ("budacastle", "Buda Castle", "HU", None, "Budapest", 47.4962, 19.0396, "wall"),
    ("fishermansbastion", "Fisherman's Bastion", "HU", None, "Budapest", 47.5022, 19.0348, "spire"),
    ("chainbridge", "Széchenyi Chain Bridge", "HU", None, "Budapest", 47.4990, 19.0437, "bridge"),
    ("bratislavacastle", "Bratislava Castle", "SK", None, "Bratislava", 48.1421, 17.1000, "wall"),
    ("ljubljanacastle", "Ljubljana Castle", "SI", None, "Ljubljana", 46.0489, 14.5083, "wall"),
    ("lakebled", "Lake Bled", "SI", None, "Bled", 46.3612, 14.0938, "temple"),
    ("diocletianspalace", "Diocletian's Palace", "HR", None, "Split", 43.5081, 16.4402, "temple"),
    ("zagrebcathedral", "Zagreb Cathedral", "HR", None, "Zagreb", 45.8144, 15.9799, "spire"),
    ("plitvice", "Plitvice Lakes", "HR", None, None, 44.8654, 15.5820, "peak"),
    ("brancastle", "Bran Castle", "RO", None, "Bran", 45.5150, 25.3672, "wall"),
    ("palaceofparliament", "Palace of the Parliament", "RO", None, "Bucharest", 44.4275, 26.0875, "temple"),
    ("nevskycathedral", "Alexander Nevsky Cathedral", "BG", None, "Sofia", 42.6958, 23.3329, "dome"),
    ("kalemegdan", "Kalemegdan Fortress", "RS", None, "Belgrade", 44.8231, 20.4508, "wall"),
    ("bascarsija", "Baščaršija", "BA", None, "Sarajevo", 43.8594, 18.4313, "gate"),
    ("starimost", "Stari Most", "BA", None, "Mostar", 43.3370, 17.8150, "bridge"),
    ("kotoroldtown", "Kotor Old Town", "ME", None, "Kotor", 42.4247, 18.7712, "wall"),
    ("delphi", "Delphi", "GR", None, None, 38.4823, 22.5013, "temple"),
    ("meteora", "Meteora", "GR", None, None, 39.7217, 21.6306, "temple"),
    ("mykonoswindmills", "Mykonos Windmills", "GR", None, "Mykonos", 37.4443, 25.3256, "windmill"),
    ("rhodesoldtown", "Rhodes Old Town", "GR", None, "Rhodes", 36.4439, 28.2263, "wall"),
    ("mountolympus", "Mount Olympus", "GR", None, None, 40.0797, 22.3567, "peak"),
    ("knossos", "Knossos", "GR", None, "Heraklion", 35.2985, 25.1631, "temple"),
    ("bluemosque", "Blue Mosque", "TR", None, "Istanbul", 41.0054, 28.9768, "dome"),
    ("topkapi", "Topkapı Palace", "TR", None, "Istanbul", 41.0115, 28.9834, "temple"),
    ("cappadocia", "Cappadocia", "TR", None, "Göreme", 38.6431, 34.8289, "peak"),
    ("pamukkale", "Pamukkale", "TR", None, None, 37.9200, 29.1208, "peak"),
    ("ephesus", "Ephesus", "TR", None, "Selçuk", 37.9419, 27.3422, "temple"),
    ("nyhavn", "Nyhavn", "DK", None, "Copenhagen", 55.6797, 12.5913, "bridge"),
    ("tivoli", "Tivoli Gardens", "DK", None, "Copenhagen", 55.6736, 12.5681, "gate"),
    ("kronborg", "Kronborg Castle", "DK", None, "Helsingør", 56.0391, 12.6217, "wall"),
    ("royalpalacestockholm", "Stockholm Palace", "SE", None, "Stockholm", 59.3268, 18.0717, "temple"),
    ("icehotel", "ICEHOTEL", "SE", None, "Jukkasjärvi", 67.8507, 20.5960, "dome"),
    ("bryggen", "Bryggen", "NO", None, "Bergen", 60.3973, 5.3242, "gate"),
    ("osloopera", "Oslo Opera House", "NO", None, "Oslo", 59.9075, 10.7535, "sails"),
    ("arcticcathedral", "Arctic Cathedral", "NO", None, "Tromsø", 69.6481, 18.9873, "spire"),
    ("lofoten", "Lofoten", "NO", None, "Reine", 67.9324, 13.0873, "peak"),
    ("preikestolen", "Preikestolen", "NO", None, None, 58.9864, 6.1904, "peak"),
    ("suomenlinna", "Suomenlinna", "FI", None, "Helsinki", 60.1430, 24.9870, "wall"),
    ("turkucastle", "Turku Castle", "FI", None, "Turku", 60.4353, 22.2287, "wall"),
    ("hallgrimskirkja", "Hallgrímskirkja", "IS", None, "Reykjavík", 64.1417, -21.9266, "spire"),
    ("gullfoss", "Gullfoss", "IS", None, None, 64.3271, -20.1199, "peak"),
    ("thingvellir", "Þingvellir", "IS", None, None, 64.2559, -21.1298, "peak"),
    ("reynisfjara", "Reynisfjara", "IS", None, None, 63.4044, -19.0458, "peak"),
    ("jokulsarlon", "Jökulsárlón", "IS", None, None, 64.0784, -16.2306, "peak"),
    ("rigaoldtown", "House of the Blackheads", "LV", None, "Riga", 56.9475, 24.1069, "gate"),
    ("tallinnoldtown", "Tallinn Old Town", "EE", None, "Tallinn", 59.4372, 24.7454, "wall"),
    ("gediminastower", "Gediminas Tower", "LT", None, "Vilnius", 54.6868, 25.2906, "wall"),
    ("trakaicastle", "Trakai Island Castle", "LT", None, "Trakai", 54.6522, 24.9339, "wall"),
    ("hillofcrosses", "Hill of Crosses", "LT", None, None, 56.0153, 23.4167, "temple"),
    ("domeoftherock", "Dome of the Rock", "IL", None, "Jerusalem", 31.7780, 35.2354, "dome"),
    ("masada", "Masada", "IL", None, None, 31.3156, 35.3539, "wall"),
    ("sheikhzayedmosque", "Sheikh Zayed Grand Mosque", "AE", None, "Abu Dhabi", 24.4128, 54.4749, "dome"),
    ("karnak", "Karnak Temple", "EG", None, "Luxor", 25.7188, 32.6573, "temple"),
    ("abusimbel", "Abu Simbel", "EG", None, None, 22.3372, 31.6258, "temple"),
    ("koutoubia", "Koutoubia Mosque", "MA", None, "Marrakech", 31.6236, -7.9934, "spire"),
    ("victoriafalls", "Victoria Falls", "ZM", None, "Livingstone", -17.9244, 25.8572, "peak"),
    ("ngorongoro", "Ngorongoro Crater", "TZ", None, None, -3.2417, 35.4867, "peak"),
    ("capeofgoodhope", "Cape of Good Hope", "ZA", None, None, -34.3568, 18.4974, "peak"),
    ("sossusvlei", "Sossusvlei", "NA", None, None, -24.7391, 15.3400, "peak"),
    ("lalibela", "Lalibela Churches", "ET", None, None, 12.0317, 39.0411, "temple"),
    ("avenueofthebaobabs", "Avenue of the Baobabs", "MG", None, None, -20.2500, 44.4167, "peak"),
    ("stonetown", "Stone Town", "TZ", None, "Zanzibar", -6.1624, 39.1927, "gate"),
    ("indiagate", "India Gate", "IN", None, "New Delhi", 28.6129, 77.2295, "gate"),
    ("redfort", "Red Fort", "IN", None, "Delhi", 28.6562, 77.2410, "wall"),
    ("lotustemple", "Lotus Temple", "IN", None, "New Delhi", 28.5535, 77.2588, "sails"),
    ("hawamahal", "Hawa Mahal", "IN", None, "Jaipur", 26.9239, 75.8267, "temple"),
    ("amberfort", "Amber Fort", "IN", None, "Jaipur", 26.9855, 75.8513, "wall"),
    ("varanasighats", "Varanasi Ghats", "IN", None, "Varanasi", 25.3060, 83.0107, "temple"),
    ("mysorepalace", "Mysore Palace", "IN", None, "Mysuru", 12.3052, 76.6552, "dome"),
    ("hampi", "Hampi", "IN", None, "Hampi", 15.3350, 76.4600, "temple"),
    ("gatewayofindia", "Gateway of India", "IN", None, "Mumbai", 18.9220, 72.8347, "gate"),
    ("oldgoa", "Basilica of Bom Jesus", "IN", None, "Old Goa", 15.5009, 73.9116, "temple"),
    ("boudhanath", "Boudhanath Stupa", "NP", None, "Kathmandu", 27.7215, 85.3620, "pagoda"),
    ("everest", "Mount Everest", "CN", None, None, 27.9881, 86.9250, "peak"),
    ("sigiriya", "Sigiriya", "LK", None, None, 7.9570, 80.7603, "peak"),
    ("gallefort", "Galle Fort", "LK", None, "Galle", 6.0300, 80.2167, "wall"),
    ("tigersnest", "Paro Taktsang", "BT", None, "Paro", 27.4919, 89.3634, "temple"),
    ("forbiddencity", "Forbidden City", "CN", None, "Beijing", 39.9163, 116.3972, "temple"),
    ("templeofheaven", "Temple of Heaven", "CN", None, "Beijing", 39.8822, 116.4066, "pagoda"),
    ("summerpalace", "Summer Palace", "CN", None, "Beijing", 39.9998, 116.2755, "pagoda"),
    ("orientalpearl", "Oriental Pearl Tower", "CN", None, "Shanghai", 31.2397, 121.4900, "spire"),
    ("terracottaarmy", "Terracotta Army", "CN", None, "Xi'an", 34.3853, 109.2785, "temple"),
    ("liriver", "Li River", "CN", None, "Yangshuo", 24.9010, 110.4865, "peak"),
    ("zhangjiajie", "Zhangjiajie", "CN", None, None, 29.3153, 110.4341, "peak"),
    ("leshanbuddha", "Leshan Giant Buddha", "CN", None, "Leshan", 29.5446, 103.7697, "statue"),
    ("huangshan", "Huangshan", "CN", None, None, 30.1300, 118.1700, "peak"),
    ("potalapalace", "Potala Palace", "CN", None, "Lhasa", 29.6578, 91.1168, "temple"),
    ("tokyoskytree", "Tokyo Skytree", "JP", None, "Tokyo", 35.7101, 139.8107, "spire"),
    ("osakacastle", "Osaka Castle", "JP", None, "Osaka", 34.6873, 135.5259, "pagoda"),
    ("himejicastle", "Himeji Castle", "JP", None, "Himeji", 34.8394, 134.6939, "pagoda"),
    ("todaiji", "Tōdai-ji", "JP", None, "Nara", 34.6889, 135.8398, "temple"),
    ("atomicbombdome", "Atomic Bomb Dome", "JP", None, "Hiroshima", 34.3955, 132.4536, "dome"),
    ("kamakurabuddha", "Great Buddha of Kamakura", "JP", None, "Kamakura", 35.3168, 139.5358, "statue"),
    ("nseoultower", "N Seoul Tower", "KR", None, "Seoul", 37.5512, 126.9882, "spire"),
    ("hallasan", "Hallasan", "KR", None, None, 33.3617, 126.5292, "peak"),
    ("watarun", "Wat Arun", "TH", None, "Bangkok", 13.7437, 100.4889, "pagoda"),
    ("doisuthep", "Wat Phra That Doi Suthep", "TH", None, "Chiang Mai", 18.8050, 98.9217, "pagoda"),
    ("ayutthaya", "Ayutthaya", "TH", None, "Ayutthaya", 14.3586, 100.5684, "temple"),
    ("hoian", "Hội An", "VN", None, "Hoi An", 15.8801, 108.3380, "gate"),
    ("huecitadel", "Imperial City of Huế", "VN", None, "Hue", 16.4698, 107.5780, "gate"),
    ("saigonnotredame", "Saigon Notre-Dame Basilica", "VN", None, "Ho Chi Minh City", 10.7798, 106.6990, "spire"),
    ("luangprabang", "Luang Prabang", "LA", None, "Luang Prabang", 19.8917, 102.1350, "pagoda"),
    ("bagan", "Bagan", "MM", None, None, 21.1717, 94.8585, "pagoda"),
    ("shwedagon", "Shwedagon Pagoda", "MM", None, "Yangon", 16.7983, 96.1496, "pagoda"),
    ("batucaves", "Batu Caves", "MY", None, "Kuala Lumpur", 3.2379, 101.6840, "temple"),
    ("tanahlot", "Tanah Lot", "ID", None, "Tabanan", -8.6213, 115.0868, "temple"),
    ("mountbatur", "Mount Batur", "ID", None, None, -8.2420, 115.3750, "peak"),
    ("mayon", "Mayon Volcano", "PH", None, None, 13.2543, 123.6861, "peak"),
    ("merlion", "Merlion", "SG", None, "Singapore", 1.2868, 103.8545, "statue"),
    ("empirestate", "Empire State Building", "US", "NY", "New York", 40.7484, -73.9857, "spire"),
    ("brooklynbridge", "Brooklyn Bridge", "US", "NY", "New York", 40.7061, -73.9969, "bridge"),
    ("massachusettsstatehouse", "Massachusetts State House", "US", "MA", "Boston", 42.3588, -71.0637, "dome"),
    ("independencehall", "Independence Hall", "US", "PA", "Philadelphia", 39.9495, -75.1501, "clockTower"),
    ("lincolnmemorial", "Lincoln Memorial", "US", "DC", "Washington", 38.8893, -77.0502, "temple"),
    ("stlouiscathedral", "St. Louis Cathedral", "US", "LA", "New Orleans", 29.9584, -90.0634, "spire"),
    ("ussarizona", "USS Arizona Memorial", "US", "HI", "Honolulu", 21.3649, -157.9500, "sails"),
    ("haleakala", "Haleakalā", "US", "HI", None, 20.7010, -156.1700, "peak"),
    ("napalicoast", "Nāpali Coast", "US", "HI", None, 22.1841, -159.6397, "peak"),
    ("halfdome", "Half Dome", "US", "CA", None, 37.7460, -119.5330, "peak"),
    ("generalsherman", "General Sherman Tree", "US", "CA", None, 36.5819, -118.7510, "peak"),
    ("joshuatree", "Joshua Tree", "US", "CA", None, 33.8734, -115.9010, "peak"),
    ("badwaterbasin", "Badwater Basin", "US", "CA", None, 36.2303, -116.7674, "peak"),
    ("laketahoe", "Lake Tahoe", "US", "CA", None, 39.0968, -120.0324, "peak"),
    ("hollywoodsign", "Hollywood Sign", "US", "CA", "Los Angeles", 34.1341, -118.3215, "gate"),
    ("santamonicapier", "Santa Monica Pier", "US", "CA", "Santa Monica", 34.0100, -118.4960, "sails"),
    ("balboapark", "Balboa Park", "US", "CA", "San Diego", 32.7341, -117.1446, "spire"),
    ("bixbybridge", "Bixby Creek Bridge", "US", "CA", "Big Sur", 36.3714, -121.9017, "bridge"),
    ("multnomahfalls", "Multnomah Falls", "US", "OR", None, 45.5762, -122.1158, "bridge"),
    ("mountrainier", "Mount Rainier", "US", "WA", None, 46.8523, -121.7603, "peak"),
    ("redrocks", "Red Rocks Amphitheatre", "US", "CO", "Morrison", 39.6654, -105.2057, "arena"),
    ("rockymountainnp", "Rocky Mountain National Park", "US", "CO", None, 40.3428, -105.6836, "peak"),
    ("delicatearch", "Delicate Arch", "US", "UT", None, 38.7436, -109.4993, "gate"),
    ("zionnp", "Zion National Park", "US", "UT", None, 37.2982, -113.0263, "peak"),
    ("brycecanyon", "Bryce Canyon", "US", "UT", None, 37.5930, -112.1870, "peak"),
    ("grandteton", "Grand Teton", "US", "WY", None, 43.7410, -110.8024, "peak"),
    ("badlands", "Badlands National Park", "US", "SD", None, 43.8554, -102.3397, "peak"),
    ("glaciernp", "Glacier National Park", "US", "MT", None, 48.6968, -113.7184, "peak"),
    ("monumentvalley", "Monument Valley", "US", "AZ", None, 36.9830, -110.1120, "peak"),
    ("antelopecanyon", "Antelope Canyon", "US", "AZ", None, 36.9521, -111.4410, "peak"),
    ("sedona", "Cathedral Rock", "US", "AZ", "Sedona", 34.9898, -111.7870, "peak"),
    ("hooverdam", "Hoover Dam", "US", "NV", None, 36.0160, -114.7377, "wall"),
    ("canadaplace", "Canada Place", "CA", "BC", "Vancouver", 49.2888, -123.1110, "sails"),
    ("banff", "Banff", "CA", "AB", "Banff", 51.1784, -115.5708, "peak"),
    ("montrealnotredame", "Notre-Dame Basilica of Montreal", "CA", "QC", "Montreal", 45.5046, -73.5561, "spire"),
    ("chateaufrontenac", "Château Frontenac", "CA", "QC", "Québec City", 46.8122, -71.2050, "dome"),
    ("parliamenthill", "Parliament Hill", "CA", "ON", "Ottawa", 45.4215, -75.6972, "clockTower"),
    ("zocalo", "Mexico City Cathedral", "MX", None, "Mexico City", 19.4344, -99.1332, "spire"),
    ("teotihuacan", "Teotihuacán", "MX", None, None, 19.6925, -98.8437, "pyramid"),
    ("guadalajaracathedral", "Guadalajara Cathedral", "MX", None, "Guadalajara", 20.6771, -103.3474, "spire"),
    ("montealban", "Monte Albán", "MX", None, "Oaxaca", 17.0434, -96.7673, "pyramid"),
    ("tulum", "Tulum", "MX", None, "Tulum", 20.2149, -87.4293, "temple"),
    ("palenque", "Palenque", "MX", None, None, 17.4839, -92.0497, "pyramid"),
    ("antiguaguatemala", "Santa Catalina Arch", "GT", None, "Antigua Guatemala", 14.5586, -90.7295, "gate"),
    ("tikal", "Tikal", "GT", None, None, 17.2220, -89.6237, "pyramid"),
    ("mirafloreslocks", "Miraflores Locks", "PA", None, "Panama City", 8.9968, -79.5918, "gate"),
    ("arenal", "Arenal Volcano", "CR", None, None, 10.4636, -84.7034, "peak"),
    ("copan", "Copán", "HN", None, None, 14.8372, -89.1425, "pyramid"),
    ("sugarloaf", "Sugarloaf Mountain", "BR", "RJ", "Rio de Janeiro", -22.9486, -43.1571, "peak"),
    ("brasiliacathedral", "Brasília Cathedral", "BR", None, "Brasília", -15.7984, -47.8755, "dome"),
    ("casarosada", "Casa Rosada", "AR", None, "Buenos Aires", -34.6083, -58.3712, "temple"),
    ("peritomoreno", "Perito Moreno Glacier", "AR", None, None, -50.4957, -72.0308, "peak"),
    ("aconcagua", "Aconcagua", "AR", None, None, -32.6532, -70.0109, "peak"),
    ("sancristobal", "Cerro San Cristóbal", "CL", None, "Santiago", -33.4253, -70.6328, "peak"),
    ("valledelaluna", "Valle de la Luna", "CL", None, None, -22.9098, -68.2019, "peak"),
    ("moai", "Moai", "CL", None, None, -27.1128, -109.3497, "statue"),
    ("cusco", "Qorikancha", "PE", None, "Cusco", -13.5319, -71.9673, "temple"),
    ("ollantaytambo", "Ollantaytambo", "PE", None, "Ollantaytambo", -13.2568, -72.2058, "wall"),
    ("laketiticaca", "Lake Titicaca", "PE", None, "Puno", -15.8402, -70.0219, "sails"),
    ("salardeuyuni", "Salar de Uyuni", "BO", None, None, -20.1338, -67.4891, "peak"),
    ("mitaddelmundo", "Mitad del Mundo", "EC", None, "Quito", -0.0022, -78.4559, "spire"),
    ("galapagos", "Galápagos Islands", "EC", None, None, -0.7392, -90.3039, "peak"),
    ("cartagenaoldtown", "Cartagena Old Town", "CO", None, "Cartagena", 10.4236, -75.5519, "wall"),
    ("monserrate", "Monserrate", "CO", None, "Bogotá", 4.6058, -74.0566, "spire"),
    ("cocoravalley", "Cocora Valley", "CO", None, None, 4.6372, -75.5417, "peak"),
    ("angelfalls", "Angel Falls", "VE", None, None, 5.9701, -62.5362, "peak"),
    ("harbourbridge", "Sydney Harbour Bridge", "AU", "NSW", "Sydney", -33.8523, 151.2108, "bridge"),
    ("uluru", "Uluru", "AU", None, None, -25.3444, 131.0369, "peak"),
    ("flindersstreet", "Flinders Street Station", "AU", "VIC", "Melbourne", -37.8183, 144.9671, "clockTower"),
    ("storybridge", "Story Bridge", "AU", "QLD", "Brisbane", -27.4636, 153.0358, "bridge"),
    ("threesisters", "Three Sisters", "AU", "NSW", "Katoomba", -33.7359, 150.3143, "peak"),
    ("skytower", "Sky Tower", "NZ", None, "Auckland", -36.8485, 174.7622, "spire"),
    ("hobbiton", "Hobbiton", "NZ", None, "Matamata", -37.8722, 175.6822, "gate"),
    ("mountcook", "Aoraki / Mount Cook", "NZ", None, None, -43.5950, 170.1420, "peak"),
    ("remarkables", "The Remarkables", "NZ", None, "Queenstown", -45.0350, 168.7380, "peak"),
    ("annefrankhouse", "Anne Frank House", "NL", None, "Amsterdam", 52.3752, 4.8839, "temple"),  # stage 2
    ("royalpalacedam", "Royal Palace of Amsterdam", "NL", None, "Amsterdam", 52.3731, 4.8923, "dome"),  # stage 2
    ("amsterdamcentraal", "Amsterdam Centraal", "NL", None, "Amsterdam", 52.3789, 4.9003, "gate"),  # stage 2
    ("binnenhof", "Binnenhof", "NL", None, "The Hague", 52.0799, 4.3133, "dome"),  # stage 2
    ("adolphebridge", "Adolphe Bridge", "LU", None, "Luxembourg", 49.6083, 6.1278, "bridge"),  # stage 2
    ("notredamedelagarde", "Basilique Notre-Dame de la Garde", "FR", None, "Marseille", 43.2840, 5.3710, "temple"),  # stage 2
    ("chateauducsdebretagne", "Château des ducs de Bretagne", "FR", None, "Nantes", 47.2162, -1.5498, "dome"),  # stage 2
    ("grandplacelille", "Grand-Place de Lille", "FR", None, "Lille", 50.6369, 3.0635, "temple"),  # stage 2
    ("capitoletoulouse", "Capitole de Toulouse", "FR", None, "Toulouse", 43.6045, 1.4440, "temple"),  # stage 2
    ("romerfrankfurt", "Römer", "DE", None, "Frankfurt", 50.1104, 8.6821, "temple"),  # stage 2
    ("volkerschlachtdenkmal", "Monument to the Battle of the Nations", "DE", None, "Leipzig", 51.3122, 12.4133, "peak"),  # stage 2
    ("nurembergcastle", "Imperial Castle of Nuremberg", "DE", None, "Nuremberg", 49.4577, 11.0758, "dome"),  # stage 2
    ("freiburgminster", "Freiburg Minster", "DE", None, "Freiburg", 47.9954, 7.8524, "spire"),  # stage 2
    ("manchestertownhall", "Manchester Town Hall", "GB", None, "Manchester", 53.4796, -2.2448, "clockTower"),  # stage 2
    ("cardiffcastle", "Cardiff Castle", "GB", None, "Cardiff", 51.4822, -3.1811, "dome"),  # stage 2
    ("titanicbelfast", "Titanic Belfast", "GB", None, "Belfast", 54.6049, -5.9097, "dome"),  # stage 2
    ("bookofkells", "Book of Kells, Trinity College", "IE", None, "Dublin", 53.3439, -6.2565, "temple"),  # stage 2
    ("naplescastelnuovo", "Castel Nuovo", "IT", None, "Naples", 40.8383, 14.2533, "dome"),  # stage 2
    ("bolognatowers", "Two Towers of Bologna", "IT", None, "Bologna", 44.4942, 11.3465, "spire"),  # stage 2
    ("moleantonelliana", "Mole Antonelliana", "IT", None, "Turin", 45.0690, 7.6932, "spire"),  # stage 2
    ("palermocathedral", "Palermo Cathedral", "IT", None, "Palermo", 38.1147, 13.3559, "temple"),  # stage 2
    ("malagacathedral", "Málaga Cathedral", "ES", None, "Málaga", 36.7200, -4.4194, "temple"),  # stage 2
    ("grazclocktower", "Graz Clock Tower", "AT", None, "Graz", 47.0737, 15.4375, "clockTower"),  # stage 2
    ("grossmunster", "Grossmünster", "CH", None, "Zurich", 47.3702, 8.5441, "temple"),  # stage 2
    ("baselminster", "Basel Minster", "CH", None, "Basel", 47.5565, 7.5922, "temple"),  # stage 2
    ("brnooldtownhall", "Old Town Hall, Brno", "CZ", None, "Brno", 49.1932, 16.6086, "spire"),  # stage 2
    ("wroclawtownhall", "Wrocław Town Hall", "PL", None, "Wrocław", 51.1097, 17.0318, "spire"),  # stage 2
    ("poznancathedral", "Poznań Cathedral", "PL", None, "Poznań", 52.4114, 16.9467, "temple"),  # stage 2
    ("gothenburgposeidon", "Poseidon Statue, Gothenburg", "SE", None, "Gothenburg", 57.6968, 11.9793, "statue"),  # stage 2
    ("aarhusdomkirke", "Aarhus Cathedral", "DK", None, "Aarhus", 56.1568, 10.2107, "temple"),  # stage 2
    ("sochiseaport", "Sochi Seaport", "RU", None, "Sochi", 43.5805, 39.7190, "spire"),  # stage 2
    ("churchonbloodekb", "Church of All Saints, Yekaterinburg", "RU", None, "Yekaterinburg", 56.8443, 60.6093, "temple"),  # stage 2
    ("novosibirskopera", "Novosibirsk Opera and Ballet Theatre", "RU", None, "Novosibirsk", 55.0288, 82.9226, "dome"),  # stage 2
    ("nizhnynovgorodkremlin", "Nizhny Novgorod Kremlin", "RU", None, "Nizhny Novgorod", 56.3286, 44.0014, "wall"),  # stage 2
    ("russkybridge", "Russky Bridge", "RU", None, "Vladivostok", 43.0635, 131.9090, "bridge"),  # stage 2
    ("konigsbergcathedral", "Königsberg Cathedral", "RU", None, "Kaliningrad", 54.7064, 20.5121, "temple"),  # stage 2
    ("wuhoushrine", "Wuhou Shrine", "CN", None, "Chengdu", 30.6486, 104.0475, "temple"),  # stage 2
    ("cantontower", "Canton Tower", "CN", None, "Guangzhou", 23.1059, 113.3244, "spire"),  # stage 2
    ("pinganfinance", "Ping An Finance Centre", "CN", None, "Shenzhen", 22.5333, 114.0550, "spire"),  # stage 2
    ("sunyatsenmausoleum", "Sun Yat-sen Mausoleum", "CN", None, "Nanjing", 32.0645, 118.8484, "temple"),  # stage 2
    ("elephanttrunkhill", "Elephant Trunk Hill", "CN", None, "Guilin", 25.2742, 110.2953, "peak"),  # stage 2
    ("sapporoclocktower", "Sapporo Clock Tower", "JP", None, "Sapporo", 43.0621, 141.3537, "clockTower"),  # stage 2
    ("nagoyacastle", "Nagoya Castle", "JP", None, "Nagoya", 35.1856, 136.8997, "temple"),  # stage 2
    ("fukuokatower", "Fukuoka Tower", "JP", None, "Fukuoka", 33.5933, 130.3516, "spire"),  # stage 2
    ("shuricastle", "Shuri Castle", "JP", None, "Naha", 26.2172, 127.7194, "temple"),  # stage 2
    ("victoriamemorial", "Victoria Memorial", "IN", None, "Kolkata", 22.5448, 88.3426, "dome"),  # stage 2
    ("kapaleeshwarar", "Kapaleeshwarar Temple", "IN", None, "Chennai", 13.0336, 80.2697, "temple"),  # stage 2
    ("vidhanasoudha", "Vidhana Soudha", "IN", None, "Bengaluru", 12.9796, 77.5907, "dome"),  # stage 2
    ("charminar", "Charminar", "IN", None, "Hyderabad", 17.3616, 78.4747, "gate"),  # stage 2
    ("udaipurcitypalace", "City Palace, Udaipur", "IN", None, "Udaipur", 24.5764, 73.6835, "dome"),  # stage 2
    ("goldentemple", "Golden Temple", "IN", None, "Amritsar", 31.6200, 74.8765, "temple"),  # stage 2
    ("chinesefishingnets", "Chinese Fishing Nets, Kochi", "IN", None, "Kochi", 9.9679, 76.2423, "sails"),  # stage 2
    ("dragonbridgedanang", "Dragon Bridge", "VN", None, "Da Nang", 16.0613, 108.2272, "bridge"),  # stage 2
    ("uluwatu", "Uluwatu Temple", "ID", None, "Uluwatu", -8.8157, 115.0868, "temple"),  # stage 2
    ("museumofislamicart", "Museum of Islamic Art, Doha", "QA", None, "Doha", 25.2953, 51.5392, "dome"),  # stage 2
    ("sultanqaboosmosque", "Sultan Qaboos Grand Mosque", "OM", None, "Muscat", 23.5839, 58.3892, "temple"),  # stage 2
    ("anitkabir", "Anıtkabir", "TR", None, "Ankara", 39.9250, 32.8369, "temple"),  # stage 2
    ("saopaulocathedral", "São Paulo Cathedral", "BR", None, "São Paulo", -23.5507, -46.6344, "spire"),  # stage 2
    ("sanfranciscolapaz", "Iglesia de San Francisco, La Paz", "BO", None, "La Paz", -16.4962, -68.1375, "temple"),  # stage 2
    ("palaciosalvo", "Palacio Salvo", "UY", None, "Montevideo", -34.9069, -56.1986, "spire"),  # stage 2
    ("plazabotero", "Plaza Botero", "CO", None, "Medellín", 6.2520, -75.5681, "statue"),  # stage 2
    ("leseclaireurs", "Les Éclaireurs Lighthouse", "AR", None, "Ushuaia", -54.8719, -68.0833, "spire"),  # stage 2
    ("kicc", "Kenyatta International Convention Centre", "KE", None, "Nairobi", -1.2885, 36.8232, "spire"),  # stage 2
    ("parliamentcanberra", "Parliament House, Canberra", "AU", None, "Canberra", -35.3081, 149.1244, "dome"),  # stage 2
    ("tepapa", "Te Papa", "NZ", None, "Wellington", -41.2904, 174.7821, "dome"),  # stage 2
    ("belltowerperth", "The Bell Tower, Perth", "AU", None, "Perth", -31.9590, 115.8585, "spire"),  # stage 2
    ("mona", "MONA", "AU", None, "Hobart", -42.8124, 147.2614, "temple"),  # stage 2
    ("alamo", "The Alamo", "US", "TX", "San Antonio", 29.4259, -98.4861, "temple"),  # stage 2
    ("kennedyspacecenter", "Kennedy Space Center", "US", "FL", None, 28.5729, -80.6490, "spire"),  # stage 2
    ("georgiaaquarium", "Georgia Aquarium", "US", "GA", "Atlanta", 33.7634, -84.3951, "sails"),  # stage 2
    ("graceland", "Graceland", "US", "TN", "Memphis", 35.0477, -90.0260, "temple"),  # stage 2
    ("biltmore", "Biltmore Estate", "US", "NC", "Asheville", 35.5406, -82.5390, "dome"),  # stage 2
    ("rockandrollhall", "Rock and Roll Hall of Fame", "US", "OH", "Cleveland", 41.5085, -81.6954, "pyramid"),  # stage 2
    ("monticello", "Monticello", "US", "VA", "Charlottesville", 38.0086, -78.4532, "dome"),  # stage 2
    ("mackinacbridge", "Mackinac Bridge", "US", "MI", None, 45.8478, -84.7278, "bridge"),  # stage 2
    ("splitrocklighthouse", "Split Rock Lighthouse", "US", "MN", None, 47.1783, -91.3758, "spire"),  # stage 2
    ("indymotorspeedway", "Indianapolis Motor Speedway", "US", "IN", "Indianapolis", 39.7950, -86.2347, "arena"),  # stage 2
    ("churchilldowns", "Churchill Downs", "US", "KY", "Louisville", 38.2059, -85.7708, "spire"),  # stage 2
    ("santafeplaza", "Santa Fe Plaza", "US", "NM", "Santa Fe", 35.6876, -105.9384, "temple"),  # stage 2
    ("fortmchenry", "Fort McHenry", "US", "MD", "Baltimore", 39.2633, -76.5796, "wall"),  # stage 2
    ("rainbowrow", "Rainbow Row", "US", "SC", "Charleston", 32.7786, -79.9293, "temple"),  # stage 2
    ("milwaukeeartmuseum", "Milwaukee Art Museum", "US", "WI", "Milwaukee", 43.0401, -87.8973, "sails"),  # stage 2
    ("ussrocketcenter", "U.S. Space & Rocket Center", "US", "AL", "Huntsville", 34.7113, -86.6540, "spire"),  # stage 2
    ("okcmemorial", "Oklahoma City National Memorial", "US", "OK", "Oklahoma City", 35.4726, -97.5171, "gate"),  # stage 2
    ("monumentrocks", "Monument Rocks", "US", "KS", None, 38.7931, -100.7623, "peak"),  # stage 2
    ("chimneyrock", "Chimney Rock", "US", "NE", None, 41.7038, -103.3482, "peak"),  # stage 2
    ("mountwashington", "Mount Washington", "US", "NH", None, 44.2706, -71.3033, "peak"),  # stage 2
    ("acadianp", "Acadia National Park", "US", "ME", None, 44.3386, -68.2733, "peak"),  # stage 2
    ("olympicnp", "Olympic National Park", "US", "WA", None, 47.8021, -123.6044, "peak"),  # stage 2
    ("hawaiivolcanoes", "Hawaiʻi Volcanoes National Park", "US", "HI", None, 19.4194, -155.2885, "peak"),  # stage 2
    ("evergladesnp", "Everglades National Park", "US", "FL", None, 25.2866, -80.8987, "peak"),  # stage 2
    ("greatsmokymountains", "Great Smoky Mountains National Park", "US", "TN", None, 35.6118, -83.4895, "peak"),  # stage 2
    ("shenandoahnp", "Shenandoah National Park", "US", "VA", None, 38.4927, -78.4285, "peak"),  # stage 2
    ("canyonlands", "Canyonlands National Park", "US", "UT", None, 38.3269, -109.8783, "peak"),  # stage 2
    ("mesaverde", "Mesa Verde National Park", "US", "CO", None, 37.2309, -108.4618, "peak"),  # stage 2
    ("theodorerooseveltnp", "Theodore Roosevelt National Park", "US", "ND", None, 46.9790, -103.5387, "peak"),  # stage 2
    ("channelislands", "Channel Islands National Park", "US", "CA", None, 34.0069, -119.7785, "peak"),  # stage 2
    ("redwoodnp", "Redwood National Park", "US", "CA", None, 41.4582, -124.0499, "peak"),  # stage 2
    ("craterlake", "Crater Lake National Park", "US", "OR", None, 42.9446, -122.1090, "peak"),  # stage 2
    ("whitesands", "White Sands National Park", "US", "NM", None, 32.7792, -106.1718, "peak"),  # stage 2
    ("carlsbadcaverns", "Carlsbad Caverns National Park", "US", "NM", None, 32.1479, -104.5567, "peak"),  # stage 2
    ("bigbend", "Big Bend National Park", "US", "TX", None, 29.1275, -103.2425, "peak"),  # stage 2
    ("mammothcave", "Mammoth Cave National Park", "US", "KY", None, 37.1862, -86.1005, "peak"),  # stage 2
    ("hotspringsnp", "Hot Springs National Park", "US", "AR", None, 34.5133, -93.0535, "peak"),  # stage 2
    ("kenaifjords", "Kenai Fjords National Park", "US", "AK", None, 59.9176, -149.9876, "peak"),  # stage 2
    ("saguaro", "Saguaro National Park", "US", "AZ", None, 32.2967, -110.9814, "peak"),  # stage 2
    ("blackcanyon", "Black Canyon of the Gunnison National Park", "US", "CO", None, 38.5754, -107.7416, "peak"),  # stage 2
    ("greatsanddunes", "Great Sand Dunes National Park", "US", "CO", None, 37.7911, -105.5943, "peak"),  # stage 2
    ("capitolreef", "Capitol Reef National Park", "US", "UT", None, 38.3670, -111.2619, "peak"),  # stage 2
    ("pinnacles", "Pinnacles National Park", "US", "CA", None, 36.4906, -121.1825, "peak"),  # stage 2
    ("jaspernp", "Jasper National Park", "CA", "AB", None, 52.8736, -118.0822, "peak"),  # stage 2
    ("yohonp", "Yoho National Park", "CA", "BC", None, 51.4667, -116.5833, "peak"),  # stage 2
    ("grosmorne", "Gros Morne National Park", "CA", "NL", None, 49.6500, -57.7833, "peak"),  # stage 2
    ("serengeti", "Serengeti National Park", "TZ", None, None, -2.3333, 34.8333, "peak"),  # stage 2
    ("ngorongorotz", "Ngorongoro Crater", "TZ", None, None, -3.2167, 35.5833, "peak"),  # stage 2
    ("krugernp", "Kruger National Park", "ZA", None, None, -24.0050, 31.4950, "peak"),  # stage 2
    ("kakadu", "Kakadu National Park", "AU", None, None, -13.0544, 132.2617, "peak"),  # stage 2
    ("etosha", "Etosha National Park", "NA", None, None, -18.8556, 16.3293, "peak"),  # stage 2
    ("lencois", "Lençóis Maranhenses", "BR", None, None, -2.5478, -43.1228, "peak"),  # stage 2
    ("pantanal", "Pantanal", "BR", None, None, -17.5833, -57.5000, "peak"),  # stage 2
    ("fortandshalamargardensinlahore", "Fort and Shalamar Gardens in Lahore", "PK", None, "Lahore", 31.5903, 74.3097, "dome"),  # stage 2
    ("historiccairo", "Historic Cairo", "EG", None, "Cairo", 30.0500, 31.2611, "temple"),  # stage 2
    ("centralsectoroftheimperialcita", "Central Sector of the Imperial Citadel of Thang Long - Hanoi", "VN", None, "Hanoi", 21.0394, 105.8372, "dome"),  # stage 2
    ("historiccentreoflima", "Historic Centre of Lima", "PE", None, "Lima", -12.0514, -77.0431, "temple"),  # stage 2
    ("golestanpalace", "Golestan Palace", "IR", None, "Tehran", 35.6804, 51.4205, "dome"),  # stage 2
    ("robbenisland", "Robben Island", "ZA", None, "Cape Town", -33.8000, 18.3667, "peak"),  # stage 2
    ("historicjeddahthegatetomakkah", "Historic Jeddah, the Gate to Makkah", "SA", None, "Jeddah", 21.4839, 39.1875, "gate"),  # stage 2
    ("atturaifdistrictinaddiriyah", "At-Turaif District in ad-Dir'iyah", "SA", None, "Riyadh", 24.7341, 46.5725, "temple"),  # stage 2
    ("baroquechurchesofthephilippine", "Baroque Churches of the Philippines", "PH", None, "Quezon City", 14.5900, 120.9700, "temple"),  # stage 2
    ("ciudaduniversitariadecaracas", "Ciudad Universitaria de Caracas", "VE", None, "Caracas", 10.4907, -66.8907, "temple"),  # stage 2
    ("kievsaintsophiacathedralandrel", "Kiev: Saint-Sophia Cathedral and Related Monastic Buildings, Kiev-Pechersk Lavra", "UA", None, "Kyiv", 50.4526, 30.5169, "temple"),  # stage 2
    ("pampulhamodernensemble", "Pampulha Modern Ensemble", "BR", None, "Belo Horizonte", -19.8519, -43.9736, "temple"),  # stage 2
    ("historiccentreofsalvadordebahi", "Historic Centre of Salvador de Bahia", "BR", None, "Salvador", -12.9667, -38.5000, "temple"),  # stage 2
    ("kasbahofalgiers", "Kasbah of Algiers", "DZ", None, "Algiers", 36.7833, 3.0603, "temple"),  # stage 2
    ("oldhavanaanditsfortificationsy", "Old Havana and its Fortification System", "CU", None, "Havana", 23.1333, -82.3500, "dome"),  # stage 2
    ("jesuitblockandestanciasofcordo", "Jesuit Block and Estancias of Córdoba", "AR", None, "Córdoba", -31.4206, -64.1911, "temple"),  # stage 2
    ("ancientcityofaleppo", "Ancient City of Aleppo", "SY", None, "Aleppo", 36.2333, 37.1667, "temple"),  # stage 2
    ("historiccentreofpuebla", "Historic Centre of Puebla", "MX", None, "Puebla", 19.0472, -98.2083, "temple"),  # stage 2
    ("rabatmoderncapitalandhistoricc", "Rabat, Modern Capital and Historic City: a Shared Heritage", "MA", None, "Rabat", 34.0242, -6.8228, "temple"),  # stage 2
    ("erbilcitadel", "Erbil Citadel", "IQ", None, "Erbil", 36.1911, 44.0092, "dome"),  # stage 2
    ("historicmonumentszoneofquereta", "Historic Monuments Zone of Querétaro", "MX", None, "Santiago de Querétaro", 20.5833, -100.3667, "temple"),  # stage 2
    ("ancientcityofdamascus", "Ancient City of Damascus", "SY", None, "Damascus", 33.5114, 36.3064, "temple"),  # stage 2
    ("meidanemamesfahan", "Meidan Emam, Esfahan", "IR", None, "Isfahan", 32.6574, 51.6778, "temple"),  # stage 2
    ("tabrizhistoricbazaarcomplex", "Tabriz Historic Bazaar Complex", "IR", None, "Tabriz", 38.0814, 46.2931, "temple"),  # stage 2
    ("gochanghwasunandganghwadolmens", "Gochang, Hwasun and Ganghwa Dolmen Sites", "KR", None, "Gwangju", 34.9667, 126.9292, "temple"),  # stage 2
    ("royalhillofambohimanga", "Royal Hill of Ambohimanga", "MG", None, "Antananarivo", -18.7592, 47.5628, "temple"),  # stage 2
    ("fortjesusmombasa", "Fort Jesus, Mombasa", "KE", None, "Mombasa", -4.0628, 39.6794, "dome"),  # stage 2
    ("medinaoffez", "Medina of Fez", "MA", None, "Fes", 34.0611, -4.9778, "temple"),  # stage 2
    ("historicalcentreofthecityofare", "Historical Centre of the City of Arequipa", "PE", None, "Arequipa", -16.4000, -71.5333, "temple"),  # stage 2
    ("medinaoftunis", "Medina of Tunis", "TN", None, "Tunis", 36.8167, 10.1667, "temple"),  # stage 2
    ("joyadecerenarchaeologicalsite", "Joya de Cerén Archaeological Site", "SV", None, "San Salvador", 13.8275, -89.3692, "temple"),  # stage 2
    ("whitecityoftelavivthemodernmov", "White City of Tel-Aviv -- the Modern Movement", "IL", None, "Tel Aviv", 32.0667, 34.7833, "temple"),  # stage 2
    ("paleochristianandbyzantinemonu", "Paleochristian and Byzantine Monuments of Thessalonika", "GR", None, "Thessaloníki", 40.6383, 22.9650, "temple"),  # stage 2
    ("bahaiholyplacesinhaifaandthewe", "Bahá’i Holy Places in Haifa and the Western Galilee", "IL", None, "Haifa", 32.8294, 34.9716, "temple"),  # stage 2
    ("madriuperafitaclarorvalley", "Madriu-Perafita-Claror Valley", "AD", None, None, 42.4947, 1.5956, "peak"),  # stage 2
    ("culturalsitesofalainhafithilib", "Cultural Sites of Al Ain (Hafit, Hili, Bidaa Bint Saud and Oases Areas)", "AE", None, "Al Ain City", 24.0678, 55.8064, "temple"),  # stage 2
    ("butrint", "Butrint", "AL", None, None, 39.7511, 20.0261, "temple"),  # stage 2
    ("historiccentresofberatandgjiro", "Historic Centres of Berat and Gjirokastra", "AL", None, None, 40.0694, 20.1333, "temple"),  # stage 2
    ("cuevadelasmanosriopinturas", "Cueva de las Manos, Río Pinturas", "AR", None, None, -47.1500, -70.6667, "temple"),  # stage 2
    ("iguazunationalpark", "Iguazu National Park", "AR", None, None, -25.5181, -54.1333, "peak"),  # stage 2
    ("ischigualastotalampayanaturalp", "Ischigualasto / Talampaya Natural Parks", "AR", None, None, -30.0000, -68.0000, "temple"),  # stage 2
    ("losglaciaresnationalpark", "Los Glaciares National Park", "AR", None, None, -50.0000, -73.2494, "peak"),  # stage 2
    ("peninsulavaldes", "Península Valdés", "AR", None, None, -42.5000, -64.0000, "temple"),  # stage 2
    ("quebradadehumahuaca", "Quebrada de Humahuaca", "AR", None, None, -23.1999, -65.3489, "temple"),  # stage 2
    ("semmeringrailway", "Semmering Railway", "AT", None, None, 47.6488, 15.8280, "temple"),  # stage 2
    ("wachauculturallandscape", "Wachau Cultural Landscape", "AT", None, "Melk", 48.3644, 15.4342, "peak"),  # stage 2
    ("australianconvictsites", "Australian Convict Sites", "AU", None, None, -33.3783, 150.9944, "temple"),  # stage 2
    ("australianfossilmammalsitesriv", "Australian Fossil Mammal Sites (Riversleigh / Naracoorte)", "AU", None, None, -19.0833, 138.7167, "temple"),  # stage 2
    ("fraserisland", "Fraser Island", "AU", None, None, -25.2167, 153.1333, "peak"),  # stage 2
    ("gondwanarainforestsofaustralia", "Gondwana Rainforests of Australia", "AU", None, None, -28.2500, 150.0500, "peak"),  # stage 2
    ("greatbarrierreef", "Great Barrier Reef", "AU", None, None, -18.2861, 147.7000, "peak"),  # stage 2
    ("greaterbluemountainsarea", "Greater Blue Mountains Area", "AU", None, None, -33.7000, 150.0000, "peak"),  # stage 2
    ("heardandmcdonaldislands", "Heard and McDonald Islands", "AU", None, None, -53.1000, 73.5000, "peak"),  # stage 2
    ("kakadunationalpark", "Kakadu National Park", "AU", None, None, -12.8333, 132.8333, "peak"),  # stage 2
    ("lordhoweislandgroup", "Lord Howe Island Group", "AU", None, None, -31.5656, 159.0883, "peak"),  # stage 2
    ("macquarieisland", "Macquarie Island", "AU", None, None, -54.5947, 158.8956, "peak"),  # stage 2
    ("ningaloocoast", "Ningaloo Coast", "AU", None, None, -22.5625, 113.8103, "temple"),  # stage 2
    ("purnululunationalpark", "Purnululu National Park", "AU", None, None, -17.5000, 128.5000, "peak"),  # stage 2
    ("sharkbaywesternaustralia", "Shark Bay, Western Australia", "AU", None, None, -25.4861, 113.4361, "temple"),  # stage 2
    ("tasmanianwilderness", "Tasmanian Wilderness", "AU", None, None, -41.5833, 145.4167, "temple"),  # stage 2
    ("wettropicsofqueensland", "Wet Tropics of Queensland", "AU", None, None, -15.6500, 144.9667, "temple"),  # stage 2
    ("willandralakesregion", "Willandra Lakes Region", "AU", None, None, -34.0000, 143.0000, "peak"),  # stage 2
    ("flemishbeguinages", "Flemish Béguinages", "BE", None, "Brussels", 51.0310, 4.4737, "temple"),  # stage 2
    ("majorminingsitesofwallonia", "Major Mining Sites of Wallonia", "BE", None, None, 50.4353, 3.8383, "wall"),  # stage 2
    ("notredamecathedralintournai", "Notre-Dame Cathedral in Tournai", "BE", None, None, 50.6060, 3.3893, "temple"),  # stage 2
    ("thefourliftsonthecanalducentre", "The Four Lifts on the Canal du Centre and their Environs, La Louvière and Le Roeulx (Hainaut)", "BE", None, None, 50.4811, 4.1372, "temple"),  # stage 2
    ("ancientcityofnessebar", "Ancient City of Nessebar", "BG", None, None, 42.6561, 27.7300, "temple"),  # stage 2
    ("madararider", "Madara Rider", "BG", None, None, 43.3000, 27.1500, "temple"),  # stage 2
    ("pirinnationalpark", "Pirin National Park", "BG", None, None, 41.7427, 23.4305, "peak"),  # stage 2
    ("rilamonastery", "Rila Monastery", "BG", None, None, 42.1167, 23.4000, "temple"),  # stage 2
    ("rockhewnchurchesofivanovo", "Rock-Hewn Churches of Ivanovo", "BG", None, None, 43.7167, 25.9667, "temple"),  # stage 2
    ("srebarnanaturereserve", "Srebarna Nature Reserve", "BG", None, None, 44.1144, 27.0781, "peak"),  # stage 2
    ("thraciantombofkazanlak", "Thracian Tomb of Kazanlak", "BG", None, None, 42.6167, 25.4000, "temple"),  # stage 2
    ("thraciantombofsveshtari", "Thracian Tomb of Sveshtari", "BG", None, None, 43.6667, 26.6667, "temple"),  # stage 2
    ("cityofpotosi", "City of Potosí", "BO", None, None, -19.5836, -65.7531, "temple"),  # stage 2
    ("fuertedesamaipata", "Fuerte de Samaipata", "BO", None, None, -18.1667, -63.8167, "temple"),  # stage 2
    ("historiccityofsucre", "Historic City of Sucre", "BO", None, None, -19.0431, -65.2592, "temple"),  # stage 2
    ("jesuitmissionsofthechiquitos", "Jesuit Missions of the Chiquitos", "BO", None, None, -16.0000, -60.5000, "temple"),  # stage 2
    ("noelkempffmercadonationalpark", "Noel Kempff Mercado National Park", "BO", None, None, -14.2667, -60.8667, "peak"),  # stage 2
    ("tiwanakuspiritualandpoliticalc", "Tiwanaku: Spiritual and Political Centre of the Tiwanaku Culture", "BO", None, None, -16.5583, -68.6778, "temple"),  # stage 2
    ("atlanticforestsoutheastreserve", "Atlantic Forest South-East Reserves", "BR", None, None, -24.1667, -48.0000, "peak"),  # stage 2
    ("brazilianatlanticislandsfernan", "Brazilian Atlantic Islands: Fernando de Noronha and Atol das Rocas Reserves", "BR", None, None, -3.8579, -32.4251, "peak"),  # stage 2
    ("centralamazonconservationcompl", "Central Amazon Conservation Complex", "BR", None, None, -2.3333, -62.0083, "temple"),  # stage 2
    ("cerradoprotectedareaschapadado", "Cerrado Protected Areas: Chapada dos Veadeiros and Emas National Parks", "BR", None, None, -14.0057, -47.6846, "peak"),  # stage 2
    ("discoverycoastatlanticforestre", "Discovery Coast Atlantic Forest Reserves", "BR", None, None, -16.5000, -39.2500, "peak"),  # stage 2
    ("historiccentreofsaoluis", "Historic Centre of São Luís", "BR", None, "São Luís", -2.5142, -44.3025, "temple"),  # stage 2
    ("historiccentreofthetownofdiama", "Historic Centre of the Town of Diamantina", "BR", None, None, -18.2333, -43.6000, "temple"),  # stage 2
    ("historiccentreofthetownofgoias", "Historic Centre of the Town of Goiás", "BR", None, None, -15.9333, -50.1334, "temple"),  # stage 2
    ("historiccentreofthetownofolind", "Historic Centre of the Town of Olinda", "BR", None, "Olinda", -8.0133, -34.8450, "temple"),  # stage 2
    ("historictownofouropreto", "Historic Town of Ouro Preto", "BR", None, None, -20.3889, -43.5056, "temple"),  # stage 2
    ("pantanalconservationarea", "Pantanal Conservation Area", "BR", None, None, -17.7167, -57.3833, "temple"),  # stage 2
    ("sanctuaryofbomjesusdocongonhas", "Sanctuary of Bom Jesus do Congonhas", "BR", None, None, -20.4997, -43.8578, "temple"),  # stage 2
    ("serradacapivaranationalpark", "Serra da Capivara National Park", "BR", None, None, -8.4167, -42.3333, "peak"),  # stage 2
    ("saofranciscosquareinthetownofs", "São Francisco Square in the Town of São Cristóvão", "BR", None, "Aracaju", -11.0161, -37.2100, "temple"),  # stage 2
    ("belizebarrierreefreservesystem", "Belize Barrier Reef Reserve System", "BZ", None, None, 16.7500, -87.0583, "peak"),  # stage 2
    ("dinosaurprovincialpark", "Dinosaur Provincial Park", "CA", None, None, 50.7678, -111.4922, "temple"),  # stage 2
    ("grosmornenationalpark", "Gros Morne National Park", "CA", None, None, 49.6125, -57.5314, "peak"),  # stage 2
    ("headsmashedinbuffalojump", "Head-Smashed-In Buffalo Jump", "CA", None, None, 49.7494, -113.6239, "temple"),  # stage 2
    ("jogginsfossilcliffs", "Joggins Fossil Cliffs", "CA", None, None, 45.7097, -64.4358, "peak"),  # stage 2
    ("landscapeofgrandpre", "Landscape of Grand Pré", "CA", None, None, 45.1183, -64.3072, "peak"),  # stage 2
    ("lanseauxmeadowsnationalhistori", "L’Anse aux Meadows National Historic Site", "CA", None, None, 51.4667, -55.6167, "temple"),  # stage 2
    ("miguashanationalpark", "Miguasha National Park", "CA", None, None, 48.1050, -66.3531, "peak"),  # stage 2
    ("mistakenpoint", "Mistaken Point", "CA", None, None, 46.6350, -53.2111, "temple"),  # stage 2
    ("nahanninationalpark", "Nahanni National Park", "CA", None, None, 61.5472, -125.5894, "peak"),  # stage 2
    ("oldtownlunenburg", "Old Town Lunenburg", "CA", None, None, 44.3761, -64.3092, "temple"),  # stage 2
    ("redbaybasquewhalingstation", "Red Bay Basque Whaling Station", "CA", None, None, 51.7269, -56.4295, "temple"),  # stage 2
    ("rideaucanal", "Rideau Canal", "CA", None, None, 44.9944, -75.7651, "temple"),  # stage 2
    ("suguanggwaay", "S<U>G</U>ang Gwaay", "CA", None, None, 52.0950, -131.2203, "temple"),  # stage 2
    ("woodbuffalonationalpark", "Wood Buffalo National Park", "CA", None, None, 59.3583, -112.2933, "peak"),  # stage 2
    ("abbeyofstgall", "Abbey of St Gall", "CH", None, None, 47.4233, 9.3778, "temple"),  # stage 2
    ("benedictineconventofstjohnatmu", "Benedictine Convent of St John at Müstair", "CH", None, None, 46.6294, 10.4476, "temple"),  # stage 2
    ("lachauxdefondsleloclewatchmaki", "La Chaux-de-Fonds / Le Locle, Watchmaking Town Planning", "CH", None, None, 47.1039, 6.8328, "temple"),  # stage 2
    ("lavauxvineyardterraces", "Lavaux, Vineyard Terraces", "CH", None, "Montreux", 46.4919, 6.7461, "temple"),  # stage 2
    ("swisstectonicarenasardona", "Swiss Tectonic Arena Sardona", "CH", None, None, 46.9167, 9.2500, "arena"),  # stage 2
    ("threecastlesdefensivewallandra", "Three Castles, Defensive Wall and Ramparts of the Market-Town of Bellinzona", "CH", None, None, 46.1931, 9.0224, "dome"),  # stage 2
    ("churchesofchiloe", "Churches of Chiloé", "CL", None, None, -42.5000, -73.7667, "temple"),  # stage 2
    ("historicquarteroftheseaportcit", "Historic Quarter of the Seaport City of Valparaíso", "CL", None, "Valparaíso", -33.0406, -71.6280, "temple"),  # stage 2
    ("humberstoneandsantalaurasaltpe", "Humberstone and Santa Laura Saltpeter Works", "CL", None, None, -20.2058, -69.7941, "peak"),  # stage 2
    ("rapanuinationalpark", "Rapa Nui National Park", "CL", None, None, -27.1500, -109.4500, "peak"),  # stage 2
    ("sewellminingtown", "Sewell Mining Town", "CL", None, None, -34.0844, -70.3828, "temple"),  # stage 2
    ("ancientbuildingcomplexinthewud", "Ancient Building Complex in the Wudang Mountains", "CN", None, None, 32.4667, 111.0000, "peak"),  # stage 2
    ("ancientcityofpingyao", "Ancient City of Ping Yao", "CN", None, None, 37.2014, 112.1544, "temple"),  # stage 2
    ("ancientvillagesinsouthernanhui", "Ancient Villages in Southern Anhui – Xidi and Hongcun", "CN", None, None, 29.9044, 117.9875, "temple"),  # stage 2
    ("capitalcitiesandtombsoftheanci", "Capital Cities and Tombs of the Ancient Koguryo Kingdom", "CN", None, None, 41.1569, 126.1872, "temple"),  # stage 2
    ("chengjiangfossilsite", "Chengjiang Fossil Site", "CN", None, None, 24.6689, 102.9772, "temple"),  # stage 2
    ("chinadanxia", "China Danxia", "CN", None, None, 28.4219, 106.0425, "temple"),  # stage 2
    ("classicalgardensofsuzhou", "Classical Gardens of Suzhou", "CN", None, None, 31.3167, 120.4500, "temple"),  # stage 2
    ("culturallandscapeofhonghehanir", "Cultural Landscape of Honghe Hani Rice Terraces", "CN", None, None, 23.0933, 102.7800, "peak"),  # stage 2
    ("dazurockcarvings", "Dazu Rock Carvings", "CN", None, None, 29.7011, 105.7050, "temple"),  # stage 2
    ("fujianemtulouem", "Fujian <em>Tulou</em>", "CN", None, None, 25.0231, 117.6858, "temple"),  # stage 2
    ("historiccentreofmacao", "Historic Centre of Macao", "CN", None, "Zhuhai", 22.1913, 113.5365, "temple"),  # stage 2
    ("historicmonumentsofdengfengint", "Historic Monuments of Dengfeng in “The Centre of Heaven and Earth”", "CN", None, None, 34.4587, 113.0677, "temple"),  # stage 2
    ("huanglongscenicandhistoricinte", "Huanglong Scenic and Historic Interest Area", "CN", None, None, 32.7542, 103.8222, "temple"),  # stage 2
    ("hubeishennongjia", "Hubei Shennongjia", "CN", None, None, 31.4697, 110.2439, "temple"),  # stage 2
    ("imperialpalacesofthemingandqin", "Imperial Palaces of the Ming and Qing Dynasties in Beijing and Shenyang", "CN", None, "Shenyang", 41.7942, 123.4469, "dome"),  # stage 2
    ("imperialtombsofthemingandqingd", "Imperial Tombs of the Ming and Qing Dynasties", "CN", None, None, 41.7072, 124.7939, "temple"),  # stage 2
    ("jiuzhaigouvalleyscenicandhisto", "Jiuzhaigou Valley Scenic and Historic Interest Area", "CN", None, None, 33.0833, 103.9167, "peak"),  # stage 2
    ("kaipingdiaolouandvillages", "Kaiping Diaolou and Villages", "CN", None, None, 22.2855, 112.5659, "temple"),  # stage 2
    ("longmengrottoes", "Longmen Grottoes", "CN", None, "Luoyang", 34.4667, 112.4667, "temple"),  # stage 2
    ("lushannationalpark", "Lushan National Park", "CN", None, None, 29.4333, 115.8667, "peak"),  # stage 2
    ("mausoleumofthefirstqinemperor", "Mausoleum of the First Qin Emperor", "CN", None, "Xi'an", 34.3833, 109.1000, "temple"),  # stage 2
    ("mogaocaves", "Mogao Caves", "CN", None, None, 40.1333, 94.8167, "peak"),  # stage 2
    ("mountqingchengandthedujiangyan", "Mount Qingcheng and the Dujiangyan Irrigation System", "CN", None, None, 31.0017, 103.6053, "peak"),  # stage 2
    ("mountsanqingshannationalpark", "Mount Sanqingshan National Park", "CN", None, None, 28.9158, 118.0644, "peak"),  # stage 2
    ("mounttaishan", "Mount Taishan", "CN", None, "Tai’an", 36.2667, 117.1000, "peak"),  # stage 2
    ("mountwutai", "Mount Wutai", "CN", None, None, 39.0306, 113.5633, "peak"),  # stage 2
    ("mountwuyi", "Mount Wuyi", "CN", None, None, 27.7167, 117.6833, "peak"),  # stage 2
    ("mountainresortanditsoutlyingte", "Mountain Resort and its Outlying Temples, Chengde", "CN", None, "Chengde", 40.9869, 117.9383, "temple"),  # stage 2
    ("oldtownoflijiang", "Old Town of Lijiang", "CN", None, None, 26.8667, 100.2333, "temple"),  # stage 2
    ("pekingmansiteatzhoukoudian", "Peking Man Site at Zhoukoudian", "CN", None, None, 39.7333, 115.9167, "temple"),  # stage 2
    ("sichuangiantpandasanctuarieswo", "Sichuan Giant Panda Sanctuaries - Wolong, Mt Siguniang and Jiajin Mountains", "CN", None, None, 30.8333, 103.0000, "peak"),  # stage 2
    ("siteofxanadu", "Site of Xanadu", "CN", None, None, 42.3580, 116.1851, "temple"),  # stage 2
    ("southchinakarst", "South China Karst", "CN", None, "Yangshuo", 24.9233, 110.3544, "temple"),  # stage 2
    ("summerpalaceanimperialgardenin", "Summer Palace, an Imperial Garden in Beijing", "CN", None, "Beijing", 39.9106, 116.1411, "dome"),  # stage 2
    ("templeandcemeteryofconfuciusan", "Temple and Cemetery of Confucius and the Kong Family Mansion in Qufu", "CN", None, "Yanzhou", 35.6117, 116.9750, "temple"),  # stage 2
    ("thegrandcanal", "The Grand Canal", "CN", None, "Luoyang", 34.6939, 112.4683, "temple"),  # stage 2
    ("thegreatwall", "The Great Wall", "CN", None, None, 40.4167, 116.0833, "wall"),  # stage 2
    ("threeparallelriversofyunnanpro", "Three Parallel Rivers of Yunnan Protected Areas", "CN", None, None, 27.8950, 98.4064, "temple"),  # stage 2
    ("tusisites", "Tusi Sites", "CN", None, None, 28.9986, 109.9669, "temple"),  # stage 2
    ("westlakeculturallandscapeofhan", "West Lake Cultural Landscape of Hangzhou", "CN", None, "Hangzhou", 30.2375, 120.1408, "peak"),  # stage 2
    ("xinjiangtianshan", "Xinjiang Tianshan", "CN", None, None, 41.9683, 80.3542, "temple"),  # stage 2
    ("yinxu", "Yin Xu", "CN", None, "Anyang", 36.1267, 114.3139, "temple"),  # stage 2
    ("yunganggrottoes", "Yungang Grottoes", "CN", None, "Datong", 40.1097, 113.1222, "temple"),  # stage 2
    ("zuojianghuashanrockartcultural", "Zuojiang Huashan Rock Art Cultural Landscape", "CN", None, None, 22.2556, 107.0231, "peak"),  # stage 2
    ("coffeeculturallandscapeofcolom", "Coffee Cultural Landscape of Colombia", "CO", None, None, 5.4717, -75.6817, "peak"),  # stage 2
    ("historiccentreofsantacruzdemom", "Historic Centre of Santa Cruz de Mompox", "CO", None, None, 9.2333, -74.4333, "temple"),  # stage 2
    ("loskatiosnationalpark", "Los Katíos National Park", "CO", None, None, 7.6667, -77.0000, "peak"),  # stage 2
    ("malpelofaunaandflorasanctuary", "Malpelo Fauna and Flora Sanctuary", "CO", None, None, 3.9667, -81.6167, "temple"),  # stage 2
    ("nationalarcheologicalparkoftie", "National Archeological Park of Tierradentro", "CO", None, None, 2.5833, -76.0333, "temple"),  # stage 2
    ("sanagustinarchaeologicalpark", "San Agustín Archaeological Park", "CO", None, None, 1.9167, -76.2333, "temple"),  # stage 2
    ("areadeconservacionguanacaste", "Area de Conservación Guanacaste", "CR", None, None, 10.8500, -85.6167, "temple"),  # stage 2
    ("cocosislandnationalpark", "Cocos Island National Park", "CR", None, None, 5.5333, -87.0667, "peak"),  # stage 2
    ("precolumbianchiefdomsettlement", "Precolumbian Chiefdom Settlements with Stone Spheres of the Diquís", "CR", None, None, 8.9114, -83.4775, "temple"),  # stage 2
    ("alejandrodehumboldtnationalpar", "Alejandro de Humboldt National Park", "CU", None, None, 20.4500, -75.0000, "peak"),  # stage 2
    ("archaeologicallandscapeofthefi", "Archaeological Landscape of the First Coffee Plantations in the South-East of Cuba", "CU", None, "Guantánamo", 20.0300, -75.3914, "peak"),  # stage 2
    ("desembarcodelgranmanationalpar", "Desembarco del Granma National Park", "CU", None, None, 19.8833, -77.6333, "peak"),  # stage 2
    ("historiccentreofcamaguey", "Historic Centre of Camagüey", "CU", None, "Camagüey", 21.3786, -77.9186, "temple"),  # stage 2
    ("sanpedrodelarocacastlesantiago", "San Pedro de la Roca Castle, Santiago de Cuba", "CU", None, "Santiago de Cuba", 19.9667, -75.8708, "dome"),  # stage 2
    ("trinidadandthevalleydelosingen", "Trinidad and the Valley de los Ingenios", "CU", None, None, 21.8031, -79.9844, "peak"),  # stage 2
    ("urbanhistoriccentreofcienfuego", "Urban Historic Centre of Cienfuegos", "CU", None, None, 22.1472, -80.4528, "temple"),  # stage 2
    ("vinalesvalley", "Viñales Valley", "CU", None, None, 22.6167, -83.7167, "peak"),  # stage 2
    ("choirokoitia", "Choirokoitia", "CY", None, None, 34.7983, 33.3433, "temple"),  # stage 2
    ("paintedchurchesinthetroodosreg", "Painted Churches in the Troodos Region", "CY", None, None, 34.9203, 33.0958, "temple"),  # stage 2
    ("paphos", "Paphos", "CY", None, None, 34.7583, 32.4056, "temple"),  # stage 2
    ("holytrinitycolumninolomouc", "Holy Trinity Column in Olomouc", "CZ", None, None, 49.5939, 17.2505, "temple"),  # stage 2
    ("kutnahorahistoricaltowncentrew", "Kutná Hora: Historical Town Centre with the Church of St Barbara and the Cathedral of Our Lady at Sedlec", "CZ", None, None, 49.9500, 15.2667, "temple"),  # stage 2
    ("lednicevalticeculturallandscap", "Lednice-Valtice Cultural Landscape", "CZ", None, None, 48.7758, 16.7750, "peak"),  # stage 2
    ("litomyslcastle", "Litomyšl Castle", "CZ", None, None, 49.8736, 16.3144, "dome"),  # stage 2
    ("pilgrimagechurchofstjohnofnepo", "Pilgrimage Church of St John of Nepomuk at Zelená Hora", "CZ", None, None, 49.5802, 15.9421, "temple"),  # stage 2
    ("abbeyandaltenmunsteroflorsch", "Abbey and Altenmünster of Lorsch", "DE", None, "Mannheim", 49.6537, 8.5686, "temple"),  # stage 2
    ("bauhausanditssitesinweimarandd", "Bauhaus and its Sites in Weimar and Dessau", "DE", None, None, 50.9748, 11.3295, "temple"),  # stage 2
    ("bergparkwilhelmshohe", "Bergpark Wilhelmshöhe", "DE", None, None, 51.3158, 9.3931, "temple"),  # stage 2
    ("carolingianwestworkandcivitasc", "Carolingian Westwork and Civitas Corvey", "DE", None, None, 51.7783, 9.4102, "temple"),  # stage 2
    ("castlesofaugustusburgandfalken", "Castles of Augustusburg and Falkenlust at Brühl", "DE", None, "Cologne", 50.8250, 6.9098, "dome"),  # stage 2
    ("collegiatechurchcastleandoldto", "Collegiate Church, Castle and Old Town of Quedlinburg", "DE", None, None, 51.7833, 11.1500, "temple"),  # stage 2
    ("fagusfactoryinalfeld", "Fagus Factory in Alfeld", "DE", None, None, 51.9836, 9.8111, "temple"),  # stage 2
    ("gardenkingdomofdessauworlitz", "Garden Kingdom of Dessau-Wörlitz", "DE", None, None, 51.8425, 12.4208, "temple"),  # stage 2
    ("historiccentresofstralsundandw", "Historic Centres of Stralsund and Wismar", "DE", None, None, 54.3025, 13.0853, "temple"),  # stage 2
    ("luthermemorialsineislebenandwi", "Luther Memorials in Eisleben and Wittenberg", "DE", None, None, 51.8647, 12.6528, "temple"),  # stage 2
    ("margravialoperahousebayreuth", "Margravial Opera House Bayreuth", "DE", None, None, 49.9444, 11.5786, "sails"),  # stage 2
    ("maulbronnmonasterycomplex", "Maulbronn Monastery Complex", "DE", None, None, 49.0008, 8.8131, "temple"),  # stage 2
    ("messelpitfossilsite", "Messel Pit Fossil Site", "DE", None, "Frankfurt", 49.9167, 8.7539, "temple"),  # stage 2
    ("minesoframmelsberghistorictown", "Mines of Rammelsberg, Historic Town of Goslar and Upper Harz Water Management  System", "DE", None, None, 51.8200, 10.3400, "temple"),  # stage 2
    ("monasticislandofreichenau", "Monastic Island of Reichenau", "DE", None, None, 47.6987, 9.0613, "peak"),  # stage 2
    ("oldtownofregensburgwithstadtam", "Old town of Regensburg with Stadtamhof", "DE", None, None, 49.0206, 12.0992, "temple"),  # stage 2
    ("palacesandparksofpotsdamandber", "Palaces and Parks of Potsdam and Berlin", "DE", None, None, 52.4000, 13.0333, "dome"),  # stage 2
    ("pilgrimagechurchofwies", "Pilgrimage Church of Wies", "DE", None, None, 47.6813, 10.9001, "temple"),  # stage 2
    ("romanmonumentscathedralofstpet", "Roman Monuments, Cathedral of St Peter and Church of Our Lady in Trier", "DE", None, None, 49.7500, 6.6333, "temple"),  # stage 2
    ("speyercathedral", "Speyer Cathedral", "DE", None, "Heidelberg", 49.3167, 8.4431, "temple"),  # stage 2
    ("stmaryscathedralandstmichaelsc", "St Mary's Cathedral and St Michael's Church at Hildesheim", "DE", None, None, 52.1528, 9.9439, "temple"),  # stage 2
    ("townhallandrolandonthemarketpl", "Town Hall and Roland on the Marketplace of Bremen", "DE", None, "Bremen", 53.0760, 8.8075, "temple"),  # stage 2
    ("townofbamberg", "Town of Bamberg", "DE", None, None, 49.8917, 10.8889, "temple"),  # stage 2
    ("uppermiddlerhinevalley", "Upper Middle Rhine Valley", "DE", None, None, 50.1736, 7.6942, "peak"),  # stage 2
    ("volklingenironworks", "Völklingen Ironworks", "DE", None, None, 49.2444, 6.8500, "temple"),  # stage 2
    ("wartburgcastle", "Wartburg Castle", "DE", None, None, 50.9668, 10.3070, "dome"),  # stage 2
    ("wurzburgresidencewiththecourtg", "Würzburg Residence with the Court Gardens and Residence Square", "DE", None, None, 49.7928, 9.9389, "temple"),  # stage 2
    ("zollvereincoalmineindustrialco", "Zollverein Coal Mine Industrial Complex in Essen", "DE", None, "Gelsenkirchen", 51.4914, 7.0461, "temple"),  # stage 2
    ("christiansfeldamoravianchurchs", "Christiansfeld, a Moravian Church Settlement", "DK", None, None, 55.3556, 9.4814, "temple"),  # stage 2
    ("ilulissaticefjord", "Ilulissat Icefjord", "DK", None, None, 69.1333, -49.5000, "peak"),  # stage 2
    ("jellingmoundsrunicstonesandchu", "Jelling Mounds, Runic Stones and Church", "DK", None, None, 55.7564, 9.4200, "temple"),  # stage 2
    ("roskildecathedral", "Roskilde Cathedral", "DK", None, None, 55.6422, 12.0797, "temple"),  # stage 2
    ("stevnsklint", "Stevns Klint", "DK", None, None, 55.2672, 12.4233, "temple"),  # stage 2
    ("theparforcehuntinglandscapeinn", "The par force hunting landscape in North Zealand", "DK", None, "Helsingør", 55.9136, 12.3578, "peak"),  # stage 2
    ("alqalaofbenihammad", "Al Qal'a of Beni Hammad", "DZ", None, None, 35.8184, 4.7868, "temple"),  # stage 2
    ("djemila", "Djémila", "DZ", None, None, 36.3206, 5.7367, "temple"),  # stage 2
    ("mzabvalley", "M'Zab Valley", "DZ", None, None, 32.4833, 3.6833, "peak"),  # stage 2
    ("tassilinajjer", "Tassili n'Ajjer", "DZ", None, None, 25.5000, 9.0000, "temple"),  # stage 2
    ("timgad", "Timgad", "DZ", None, None, 35.4500, 6.6333, "temple"),  # stage 2
    ("tipasa", "Tipasa", "DZ", None, None, 36.5500, 2.3833, "temple"),  # stage 2
    ("galapagosislands", "Galápagos Islands", "EC", None, None, -0.8167, -91.0000, "peak"),  # stage 2
    ("historiccentreofsantaanadelosr", "Historic Centre of Santa Ana de los Ríos de Cuenca", "EC", None, "Cuenca", -2.8833, -78.9833, "temple"),  # stage 2
    ("sangaynationalpark", "Sangay National Park", "EC", None, None, -1.8333, -78.3333, "peak"),  # stage 2
    ("abumena", "Abu Mena", "EG", None, None, 30.8500, 29.6667, "temple"),  # stage 2
    ("saintcatherinearea", "Saint Catherine Area", "EG", None, None, 28.5562, 33.9754, "temple"),  # stage 2
    ("wadialhitanwhalevalley", "Wadi Al-Hitan (Whale Valley)", "EG", None, None, 29.3333, 30.1833, "peak"),  # stage 2
    ("antequeradolmenssite", "Antequera Dolmens Site", "ES", None, None, 37.0250, -4.5444, "temple"),  # stage 2
    ("aranjuezculturallandscape", "Aranjuez Cultural Landscape", "ES", None, None, 40.0365, -3.6093, "peak"),  # stage 2
    ("archaeologicalensembleofmerida", "Archaeological Ensemble of Mérida", "ES", None, None, 38.9161, -6.3378, "temple"),  # stage 2
    ("archaeologicalensembleoftarrac", "Archaeological Ensemble of Tárraco", "ES", None, None, 41.1147, 1.2593, "temple"),  # stage 2
    ("archaeologicalsiteofatapuerca", "Archaeological Site of Atapuerca", "ES", None, None, 42.3714, -3.5472, "temple"),  # stage 2
    ("burgoscathedral", "Burgos Cathedral", "ES", None, None, 42.3405, -3.7048, "temple"),  # stage 2
    ("catalanromanesquechurchesofthe", "Catalan Romanesque Churches of the Vall de Boí", "ES", None, None, 42.5047, 0.8036, "temple"),  # stage 2
    ("caveofaltamiraandpaleolithicca", "Cave of Altamira and Paleolithic Cave Art of Northern Spain", "ES", None, None, 43.3825, -4.1162, "peak"),  # stage 2
    ("culturallandscapeoftheserradet", "Cultural Landscape of the Serra de Tramuntana", "ES", None, "Palma", 39.7308, 2.6947, "peak"),  # stage 2
    ("donananationalpark", "Doñana National Park", "ES", None, None, 36.9477, -6.3589, "peak"),  # stage 2
    ("garajonaynationalpark", "Garajonay National Park", "ES", None, None, 28.1262, -17.2372, "peak"),  # stage 2
    ("historicwalledtownofcuenca", "Historic Walled Town of Cuenca", "ES", None, None, 40.0766, -2.1317, "wall"),  # stage 2
    ("ibizabiodiversityandculture", "Ibiza, Biodiversity and Culture", "ES", None, None, 38.9111, 1.4352, "temple"),  # stage 2
    ("lasmedulas", "Las Médulas", "ES", None, None, 42.4694, -6.7707, "temple"),  # stage 2
    ("monasteryandsiteoftheescurialm", "Monastery and Site of the Escurial, Madrid", "ES", None, None, 40.5817, -4.1264, "temple"),  # stage 2
    ("monumentsofoviedoandthekingdom", "Monuments of Oviedo and the Kingdom of the Asturias", "ES", None, "Gijón", 43.3626, -5.8430, "temple"),  # stage 2
    ("mudejararchitectureofaragon", "Mudejar Architecture of Aragon", "ES", None, None, 40.3439, -1.1072, "temple"),  # stage 2
    ("oldcityofsalamanca", "Old City of Salamanca", "ES", None, None, 40.9652, -5.6645, "temple"),  # stage 2
    ("oldtownofcaceres", "Old Town of Cáceres", "ES", None, None, 39.4744, -6.3700, "temple"),  # stage 2
    ("palmeralofelche", "Palmeral of Elche", "ES", None, "Alicante", 38.2667, -0.7167, "temple"),  # stage 2
    ("pobletmonastery", "Poblet Monastery", "ES", None, None, 41.3808, 1.0825, "temple"),  # stage 2
    ("renaissancemonumentalensembles", "Renaissance Monumental Ensembles of Úbeda and Baeza", "ES", None, None, 38.0113, -3.3712, "temple"),  # stage 2
    ("rockartofthemediterraneanbasin", "Rock Art of the Mediterranean Basin on the Iberian Peninsula", "ES", None, None, 39.7899, -1.0333, "peak"),  # stage 2
    ("romanwallsoflugo", "Roman Walls of Lugo", "ES", None, None, 43.0111, -7.5533, "wall"),  # stage 2
    ("routesofsantiagodecompostelaic", "Routes of Santiago de Compostela: <i>Camino Francés</i> and Routes of Northern Spain", "ES", None, None, 43.3350, -6.4147, "temple"),  # stage 2
    ("royalmonasteryofsantamariadegu", "Royal Monastery of Santa María de Guadalupe", "ES", None, None, 39.4528, -5.3275, "temple"),  # stage 2
    ("sancristobaldelalaguna", "San Cristóbal de La Laguna", "ES", None, None, 28.4779, -16.3118, "temple"),  # stage 2
    ("sanmillanyusoandsusomonasterie", "San Millán Yuso and Suso Monasteries", "ES", None, None, 42.3259, -2.8650, "temple"),  # stage 2
    ("towerofhercules", "Tower of Hercules", "ES", None, "A Coruña", 43.3858, -8.4064, "spire"),  # stage 2
    ("universityandhistoricprecincto", "University and Historic Precinct of Alcalá de Henares", "ES", None, None, 40.4814, -3.3681, "temple"),  # stage 2
    ("aksum", "Aksum", "ET", None, None, 14.1302, 38.7186, "temple"),  # stage 2
    ("fasilghebbigondarregion", "Fasil Ghebbi, Gondar Region", "ET", None, "Gonder", 12.6069, 37.4662, "temple"),  # stage 2
    ("hararjugolthefortifiedhistoric", "Harar Jugol, the Fortified Historic Town", "ET", None, None, 9.3089, 42.1378, "dome"),  # stage 2
    ("konsoculturallandscape", "Konso Cultural Landscape", "ET", None, None, 5.3000, 37.4000, "peak"),  # stage 2
    ("lowervalleyoftheawash", "Lower Valley of the Awash", "ET", None, None, 11.1001, 40.5794, "peak"),  # stage 2
    ("lowervalleyoftheomo", "Lower Valley of the Omo", "ET", None, None, 4.8000, 35.9667, "peak"),  # stage 2
    ("simiennationalpark", "Simien National Park", "ET", None, None, 13.1833, 38.0667, "peak"),  # stage 2
    ("tiya", "Tiya", "ET", None, None, 8.4349, 38.6121, "temple"),  # stage 2
    ("bronzeageburialsiteofsammallah", "Bronze Age Burial Site of Sammallahdenmäki", "FI", None, None, 61.1206, 21.7775, "temple"),  # stage 2
    ("oldrauma", "Old Rauma", "FI", None, None, 61.1281, 21.5117, "temple"),  # stage 2
    ("petajavesioldchurch", "Petäjävesi Old Church", "FI", None, None, 62.2500, 25.1833, "temple"),  # stage 2
    ("verlagroundwoodandboardmill", "Verla Groundwood and Board Mill", "FI", None, None, 61.0619, 26.6408, "temple"),  # stage 2
    ("levukahistoricalporttown", "Levuka Historical Port Town", "FJ", None, None, -17.6834, 178.8345, "temple"),  # stage 2
    ("abbeychurchofsaintsavinsurgart", "Abbey Church of Saint-Savin sur Gartempe", "FR", None, None, 46.5647, 0.8661, "temple"),  # stage 2
    ("amienscathedral", "Amiens Cathedral", "FR", None, None, 49.8950, 2.3017, "temple"),  # stage 2
    ("arlesromanandromanesquemonumen", "Arles, Roman and Romanesque Monuments", "FR", None, None, 43.6776, 4.6307, "temple"),  # stage 2
    ("bordeauxportofthemoon", "Bordeaux, Port of the Moon", "FR", None, "Bordeaux", 44.8389, -0.5722, "temple"),  # stage 2
    ("bourgescathedral", "Bourges Cathedral", "FR", None, None, 47.0822, 2.3983, "temple"),  # stage 2
    ("cathedralofnotredameformerabbe", "Cathedral of Notre-Dame, Former Abbey of Saint-Rémi and Palace of Tau, Reims", "FR", None, None, 49.2533, 4.0328, "temple"),  # stage 2
    ("champagnehillsideshousesandcel", "Champagne Hillsides, Houses and Cellars", "FR", None, None, 49.0775, 3.9461, "temple"),  # stage 2
    ("chartrescathedral", "Chartres Cathedral", "FR", None, None, 48.4475, 1.4872, "temple"),  # stage 2
    ("cistercianabbeyoffontenay", "Cistercian Abbey of Fontenay", "FR", None, None, 47.6394, 4.3891, "temple"),  # stage 2
    ("decoratedcaveofpontdarcknownas", "Decorated Cave of Pont d’Arc, known as Grotte Chauvet-Pont d’Arc, Ardèche", "FR", None, None, 44.3875, 4.4161, "peak"),  # stage 2
    ("episcopalcityofalbi", "Episcopal City of Albi", "FR", None, None, 43.9283, 2.1425, "temple"),  # stage 2
    ("fortificationsofvauban", "Fortifications of Vauban", "FR", None, None, 50.2825, 2.7589, "dome"),  # stage 2
    ("fromthegreatsaltworksofsalinsl", "From the Great Saltworks of Salins-les-Bains to the Royal Saltworks of Arc-et-Senans, the Production of Open-pan Salt", "FR", None, None, 46.9375, 5.8764, "peak"),  # stage 2
    ("gulfofportocalancheofpianagulf", "Gulf of Porto: Calanche of Piana, Gulf of Girolata, Scandola Reserve", "FR", None, None, 42.3252, 8.6288, "peak"),  # stage 2
    ("historiccentreofavignonpapalpa", "Historic Centre of Avignon: Papal Palace, Episcopal Ensemble and Avignon Bridge", "FR", None, None, 43.9528, 4.8061, "bridge"),  # stage 2
    ("historicsiteoflyons", "Historic Site of Lyons", "FR", None, "Lyon", 45.7672, 4.8333, "temple"),  # stage 2
    ("jurisdictionofsaintemilion", "Jurisdiction of Saint-Emilion", "FR", None, None, 44.8947, -0.1553, "temple"),  # stage 2
    ("lagoonsofnewcaledoniareefdiver", "Lagoons of New Caledonia: Reef Diversity and Associated Ecosystems", "FR", None, None, -20.4119, 164.5664, "peak"),  # stage 2
    ("lehavrethecityrebuiltbyauguste", "Le Havre, the City Rebuilt by Auguste Perret", "FR", None, None, 49.4928, 0.1075, "temple"),  # stage 2
    ("nordpasdecalaisminingbasin", "Nord-Pas de Calais Mining Basin", "FR", None, None, 50.4625, 3.5461, "temple"),  # stage 2
    ("palaceandparkoffontainebleau", "Palace and Park of Fontainebleau", "FR", None, None, 48.4019, 2.6981, "dome"),  # stage 2
    ("pitonscirquesandrempartsofreun", "Pitons, cirques and remparts of Reunion Island", "FR", None, None, -21.0994, 55.4800, "peak"),  # stage 2
    ("placestanislasplacedelacarrier", "Place Stanislas, Place de la Carrière and Place d'Alliance in Nancy", "FR", None, None, 48.6936, 6.1833, "temple"),  # stage 2
    ("prehistoricsitesanddecoratedca", "Prehistoric Sites and Decorated Caves of the Vézère Valley", "FR", None, None, 45.0575, 1.1700, "peak"),  # stage 2
    ("provinstownofmedievalfairs", "Provins, Town of Medieval Fairs", "FR", None, None, 48.5597, 3.2989, "temple"),  # stage 2
    ("romantheatreanditssurroundings", "Roman Theatre and its Surroundings and the \"Triumphal Arch\" of Orange", "FR", None, None, 44.1357, 4.8084, "temple"),  # stage 2
    ("routesofsantiagodecompostelain", "Routes of Santiago de Compostela in France", "FR", None, None, 45.1841, 0.7229, "temple"),  # stage 2
    ("thecaussesandthecevennesmedite", "The Causses and the Cévennes, Mediterranean agro-pastoral Cultural Landscape", "FR", None, None, 44.2203, 3.4731, "peak"),  # stage 2
    ("theclimatsterroirsofburgundy", "The Climats, terroirs of Burgundy", "FR", None, None, 47.0581, 4.8644, "temple"),  # stage 2
    ("theloirevalleybetweensullysurl", "The Loire Valley between Sully-sur-Loire and Chalonnes", "FR", None, None, 47.3989, 0.7028, "peak"),  # stage 2
    ("vezelaychurchandhill", "Vézelay, Church and Hill", "FR", None, None, 47.4664, 3.7483, "temple"),  # stage 2
    ("blaenavonindustriallandscape", "Blaenavon Industrial Landscape", "GB", None, None, 51.7764, -3.0881, "peak"),  # stage 2
    ("blenheimpalace", "Blenheim Palace", "GB", None, "Oxford", 51.8419, -1.3614, "dome"),  # stage 2
    ("canterburycathedralstaugustine", "Canterbury Cathedral, St Augustine's Abbey, and St Martin's Church", "GB", None, None, 51.2800, 1.0833, "temple"),  # stage 2
    ("castlesandtownwallsofkingedwar", "Castles and Town Walls of King Edward in Gwynedd", "GB", None, None, 53.1397, -4.2769, "dome"),  # stage 2
    ("cornwallandwestdevonminingland", "Cornwall and West Devon Mining Landscape", "GB", None, None, 50.1361, -5.3836, "wall"),  # stage 2
    ("derwentvalleymills", "Derwent Valley Mills", "GB", None, "Derby", 53.0289, -1.4881, "peak"),  # stage 2
    ("dorsetandeastdevoncoast", "Dorset and East Devon Coast", "GB", None, None, 50.7056, -2.9899, "temple"),  # stage 2
    ("gorhamscavecomplex", "Gorham's Cave Complex", "GB", None, None, 36.1227, -5.3421, "peak"),  # stage 2
    ("goughandinaccessibleislands", "Gough and Inaccessible Islands", "GB", None, None, -40.3247, -9.9286, "peak"),  # stage 2
    ("heartofneolithicorkney", "Heart of Neolithic Orkney", "GB", None, None, 58.9961, -3.1887, "temple"),  # stage 2
    ("hendersonisland", "Henderson Island", "GB", None, None, -24.3667, -128.3333, "peak"),  # stage 2
    ("historictownofstgeorgeandrelat", "Historic Town of St George and Related Fortifications, Bermuda", "GB", None, None, 32.3794, -64.6778, "dome"),  # stage 2
    ("ironbridgegorge", "Ironbridge Gorge", "GB", None, "Wolverhampton", 52.6264, -2.4728, "bridge"),  # stage 2
    ("liverpoolmaritimemercantilecit", "Liverpool – Maritime Mercantile City", "GB", None, "Liverpool", 53.4067, -2.9944, "temple"),  # stage 2
    ("newlanark", "New Lanark", "GB", None, None, 55.6633, -3.7831, "temple"),  # stage 2
    ("pontcysyllteaqueductandcanal", "Pontcysyllte Aqueduct and Canal", "GB", None, None, 52.9703, -3.0878, "temple"),  # stage 2
    ("royalbotanicgardenskew", "Royal Botanic Gardens, Kew", "GB", None, "London", 51.4819, -0.2940, "temple"),  # stage 2
    ("saltaire", "Saltaire", "GB", None, "Bradford", 53.8392, -1.7883, "peak"),  # stage 2
    ("stkilda", "St Kilda", "GB", None, None, 57.8172, -8.5767, "temple"),  # stage 2
    ("studleyroyalparkincludingtheru", "Studley Royal Park including the Ruins of Fountains Abbey", "GB", None, None, 54.1161, -1.5731, "temple"),  # stage 2
    ("theforthbridge", "The Forth Bridge", "GB", None, "Edinburgh", 56.0011, -3.3889, "bridge"),  # stage 2
    ("archaeologicalsiteofaigaimoder", "Archaeological Site of Aigai (modern name Vergina)", "GR", None, None, 40.4714, 22.3183, "temple"),  # stage 2
    ("archaeologicalsiteofmystras", "Archaeological Site of Mystras", "GR", None, None, 37.0806, 22.3667, "temple"),  # stage 2
    ("archaeologicalsiteofolympia", "Archaeological Site of Olympia", "GR", None, None, 37.6500, 21.6667, "temple"),  # stage 2
    ("archaeologicalsiteofphilippi", "Archaeological Site of Philippi", "GR", None, None, 41.0147, 24.2853, "temple"),  # stage 2
    ("archaeologicalsitesofmycenaean", "Archaeological Sites of Mycenae and Tiryns", "GR", None, None, 37.7333, 22.7500, "temple"),  # stage 2
    ("monasteriesofdaphnihosioslouka", "Monasteries of Daphni, Hosios Loukas and Nea Moni of Chios", "GR", None, None, 38.4000, 22.7500, "temple"),  # stage 2
    ("mountathos", "Mount Athos", "GR", None, None, 40.2667, 24.2167, "peak"),  # stage 2
    ("oldtownofcorfu", "Old Town of Corfu", "GR", None, None, 39.6239, 19.9275, "temple"),  # stage 2
    ("pythagoreionandheraionofsamos", "Pythagoreion and Heraion of Samos", "GR", None, None, 37.6908, 26.9433, "temple"),  # stage 2
    ("sanctuaryofasklepiosatepidauru", "Sanctuary of Asklepios at Epidaurus", "GR", None, None, 37.6667, 23.1167, "temple"),  # stage 2
    ("templeofapolloepicuriusatbassa", "Temple of Apollo Epicurius at Bassae", "GR", None, None, 37.4350, 21.8969, "temple"),  # stage 2
    ("thehistoriccentrechorawiththem", "The Historic Centre (Chorá) with the Monastery of Saint-John the Theologian and the Cave of the Apocalypse on the Island of Pátmos", "GR", None, None, 37.3000, 26.5500, "temple"),  # stage 2
    ("archaeologicalparkandruinsofqu", "Archaeological Park and Ruins of Quirigua", "GT", None, None, 15.2706, -89.0403, "temple"),  # stage 2
    ("rioplatanobiospherereserve", "Río Plátano Biosphere Reserve", "HN", None, None, 15.7444, -84.6750, "peak"),  # stage 2
    ("historiccityoftrogir", "Historic City of Trogir", "HR", None, "Split", 43.5125, 16.2517, "temple"),  # stage 2
    ("starigradplain", "Stari Grad Plain", "HR", None, None, 43.1817, 16.6386, "temple"),  # stage 2
    ("thecathedralofstjamesinsibenik", "The Cathedral of St James in Šibenik", "HR", None, None, 43.7363, 15.8904, "temple"),  # stage 2
    ("earlychristiannecropolisofpecs", "Early Christian Necropolis of Pécs (Sopianae)", "HU", None, None, 46.0744, 18.2278, "temple"),  # stage 2
    ("hortobagynationalparktheipuszt", "Hortobágy National Park - the <i>Puszta</i>", "HU", None, None, 47.5946, 21.1568, "peak"),  # stage 2
    ("millenarybenedictineabbeyofpan", "Millenary Benedictine Abbey of Pannonhalma and its Natural Environment", "HU", None, None, 47.5589, 17.7844, "temple"),  # stage 2
    ("tokajwineregionhistoriccultura", "Tokaj Wine Region Historic Cultural Landscape", "HU", None, None, 48.1500, 21.3500, "peak"),  # stage 2
    ("komodonationalpark", "Komodo National Park", "ID", None, None, -8.5433, 119.4894, "peak"),  # stage 2
    ("lorentznationalpark", "Lorentz National Park", "ID", None, None, -4.7500, 137.8333, "peak"),  # stage 2
    ("prambanantemplecompounds", "Prambanan Temple Compounds", "ID", None, "Yogyakarta", -7.7522, 110.4917, "temple"),  # stage 2
    ("sangiranearlymansite", "Sangiran Early Man Site", "ID", None, "Surakarta", -7.4000, 110.8167, "temple"),  # stage 2
    ("tropicalrainforestheritageofsu", "Tropical Rainforest Heritage of Sumatra", "ID", None, None, -2.5000, 101.5000, "peak"),  # stage 2
    ("ujungkulonnationalpark", "Ujung Kulon National Park", "ID", None, None, -6.7500, 105.3333, "peak"),  # stage 2
    ("sceilgmhichil", "Sceilg Mhichíl", "IE", None, None, 51.7719, -10.5386, "temple"),  # stage 2
    ("biblicaltelsmegiddohazorbeersh", "Biblical Tels - Megiddo, Hazor, Beer Sheba", "IL", None, None, 32.5972, 35.1822, "temple"),  # stage 2
    ("cavesofmareshaandbetguvrininth", "Caves of Maresha and Bet-Guvrin in the Judean Lowlands as a Microcosm of the Land of the Caves", "IL", None, None, 31.6000, 34.8956, "peak"),  # stage 2
    ("incenseroutedesertcitiesinthen", "Incense Route - Desert Cities in the Negev", "IL", None, None, 30.5411, 35.1608, "peak"),  # stage 2
    ("necropolisofbetshearimalandmar", "Necropolis of Bet She’arim: A Landmark of Jewish Renewal", "IL", None, "Haifa", 32.7022, 35.1269, "temple"),  # stage 2
    ("oldcityofacre", "Old City of Acre", "IL", None, "Haifa", 32.9283, 35.0839, "temple"),  # stage 2
    ("sitesofhumanevolutionatmountca", "Sites of Human Evolution at Mount Carmel: The Nahal Me’arot / Wadi el-Mughara Caves", "IL", None, "Haifa", 32.6700, 34.9653, "peak"),  # stage 2
    ("ajantacaves", "Ajanta Caves", "IN", None, None, 20.5533, 75.7000, "peak"),  # stage 2
    ("archaeologicalsiteofnalandaima", "Archaeological Site of Nalanda <i>Mahavihara</i> (Nalanda University) at Nalanda, Bihar", "IN", None, "Bihār Sharīf", 25.1367, 85.4439, "temple"),  # stage 2
    ("buddhistmonumentsatsanchi", "Buddhist Monuments at Sanchi", "IN", None, None, 23.4794, 77.7397, "temple"),  # stage 2
    ("champanerpavagadharchaeologica", "Champaner-Pavagadh Archaeological Park", "IN", None, None, 22.4833, 73.5333, "temple"),  # stage 2
    ("elephantacaves", "Elephanta Caves", "IN", None, "Mumbai", 18.9667, 72.9358, "peak"),  # stage 2
    ("elloracaves", "Ellora Caves", "IN", None, "Aurangabad", 20.0264, 75.1792, "peak"),  # stage 2
    ("fatehpursikri", "Fatehpur Sikri", "IN", None, "Bharatpur", 27.0944, 77.6642, "temple"),  # stage 2
    ("greathimalayannationalparkcons", "Great Himalayan National Park Conservation Area", "IN", None, None, 31.8333, 77.5833, "peak"),  # stage 2
    ("greatlivingcholatemples", "Great Living Chola Temples", "IN", None, "Thanjavur", 10.7831, 79.1325, "temple"),  # stage 2
    ("groupofmonumentsatmahabalipura", "Group of Monuments at Mahabalipuram", "IN", None, None, 12.6167, 80.1917, "temple"),  # stage 2
    ("groupofmonumentsatpattadakal", "Group of Monuments at Pattadakal", "IN", None, None, 15.9483, 75.8167, "temple"),  # stage 2
    ("hillfortsofrajasthan", "Hill Forts of Rajasthan", "IN", None, None, 24.8833, 74.6461, "dome"),  # stage 2
    ("kaziranganationalpark", "Kaziranga National Park", "IN", None, None, 26.6667, 93.4167, "peak"),  # stage 2
    ("keoladeonationalpark", "Keoladeo National Park", "IN", None, "Bharatpur", 27.1589, 77.5086, "peak"),  # stage 2
    ("khajurahogroupofmonuments", "Khajuraho Group of Monuments", "IN", None, None, 24.8522, 79.9222, "temple"),  # stage 2
    ("khangchendzonganationalpark", "Khangchendzonga National Park", "IN", None, None, 27.7647, 88.3772, "peak"),  # stage 2
    ("mahabodhitemplecomplexatbodhga", "Mahabodhi Temple Complex at Bodh Gaya", "IN", None, "Gaya", 24.6953, 84.9939, "temple"),  # stage 2
    ("manaswildlifesanctuary", "Manas Wildlife Sanctuary", "IN", None, None, 26.7250, 91.0306, "temple"),  # stage 2
    ("mountainrailwaysofindia", "Mountain Railways of India", "IN", None, None, 11.5103, 76.9358, "peak"),  # stage 2
    ("nandadeviandvalleyofflowersnat", "Nanda Devi and Valley of Flowers National Parks", "IN", None, None, 30.7167, 79.6667, "peak"),  # stage 2
    ("ranikivavthequeensstepwellatpa", "Rani-ki-Vav (the Queen’s Stepwell) at Patan, Gujarat", "IN", None, None, 23.8589, 72.1017, "temple"),  # stage 2
    ("rocksheltersofbhimbetka", "Rock Shelters of Bhimbetka", "IN", None, None, 22.9278, 77.5833, "temple"),  # stage 2
    ("suntemplekonarak", "Sun Temple, Konârak", "IN", None, None, 19.8875, 86.0947, "temple"),  # stage 2
    ("sundarbansnationalpark", "Sundarbans National Park", "IN", None, None, 21.9450, 88.8958, "peak"),  # stage 2
    ("westernghats", "Western Ghats", "IN", None, None, 8.5297, 77.2497, "temple"),  # stage 2
    ("ashurqalatsherqat", "Ashur (Qal'at Sherqat)", "IQ", None, None, 35.4589, 43.2597, "temple"),  # stage 2
    ("hatra", "Hatra", "IQ", None, None, 35.5881, 42.7183, "temple"),  # stage 2
    ("samarraarchaeologicalcity", "Samarra Archaeological City", "IQ", None, None, 34.3410, 43.8235, "temple"),  # stage 2
    ("theahwarofsoutherniraqrefugeof", "The Ahwar of Southern Iraq: Refuge of Biodiversity and the Relict Landscape of the Mesopotamian Cities", "IQ", None, None, 31.5622, 47.6578, "peak"),  # stage 2
    ("armenianmonasticensemblesofira", "Armenian Monastic Ensembles of Iran", "IR", None, None, 38.9789, 45.4733, "temple"),  # stage 2
    ("bamanditsculturallandscape", "Bam and its Cultural Landscape", "IR", None, None, 29.1168, 58.3667, "peak"),  # stage 2
    ("bisotun", "Bisotun", "IR", None, None, 34.3883, 47.4367, "temple"),  # stage 2
    ("culturallandscapeofmaymand", "Cultural Landscape of Maymand", "IR", None, None, 30.1681, 55.3756, "peak"),  # stage 2
    ("lutdesert", "Lut Desert", "IR", None, None, 30.2161, 58.8389, "peak"),  # stage 2
    ("pasargadae", "Pasargadae", "IR", None, None, 30.1938, 53.1673, "temple"),  # stage 2
    ("persepolis", "Persepolis", "IR", None, None, 29.9344, 52.8903, "temple"),  # stage 2
    ("shahrisokhta", "Shahr-i Sokhta", "IR", None, None, 30.5939, 61.3278, "temple"),  # stage 2
    ("shushtarhistoricalhydraulicsys", "Shushtar Historical Hydraulic System", "IR", None, None, 32.0186, 48.8358, "temple"),  # stage 2
    ("soltaniyeh", "Soltaniyeh", "IR", None, None, 36.4353, 48.7967, "temple"),  # stage 2
    ("susa", "Susa", "IR", None, None, 32.1894, 48.2561, "temple"),  # stage 2
    ("takhtesoleyman", "Takht-e Soleyman", "IR", None, None, 36.6039, 47.2350, "temple"),  # stage 2
    ("tchoghazanbil", "Tchogha Zanbil", "IR", None, None, 32.0833, 48.5333, "temple"),  # stage 2
    ("thepersianqanat", "The Persian Qanat", "IR", None, None, 34.2900, 58.6544, "temple"),  # stage 2
    ("surtsey", "Surtsey", "IS", None, None, 63.3031, -20.6022, "temple"),  # stage 2
    ("18thcenturyroyalpalaceatcasert", "18th-Century Royal Palace at Caserta with the Park, the Aqueduct of Vanvitelli, and the San Leucio Complex", "IT", None, None, 41.0733, 14.3264, "dome"),  # stage 2
    ("archaeologicalareaandthepatria", "Archaeological Area and the Patriarchal Basilica of Aquileia", "IT", None, None, 45.7683, 13.3675, "temple"),  # stage 2
    ("archaeologicalareaofagrigento", "Archaeological Area of Agrigento", "IT", None, None, 37.2897, 13.5933, "temple"),  # stage 2
    ("botanicalgardenortobotanicopad", "Botanical Garden (Orto Botanico), Padua", "IT", None, None, 45.3991, 11.8807, "temple"),  # stage 2
    ("casteldelmonte", "Castel del Monte", "IT", None, None, 41.0848, 16.2709, "temple"),  # stage 2
    ("cathedraltorrecivicaandpiazzag", "Cathedral, Torre Civica and Piazza Grande, Modena", "IT", None, None, 44.6462, 10.9257, "temple"),  # stage 2
    ("cilentoandvallodidianonational", "Cilento and Vallo di Diano National Park with the Archeological Sites of Paestum and Velia, and the Certosa di Padula", "IT", None, None, 40.2833, 15.2667, "peak"),  # stage 2
    ("cityofvicenzaandthepalladianvi", "City of Vicenza and the Palladian Villas of the Veneto", "IT", None, None, 45.5492, 11.5494, "temple"),  # stage 2
    ("costieraamalfitana", "Costiera Amalfitana", "IT", None, "Positano", 40.6500, 14.6000, "temple"),  # stage 2
    ("crespidadda", "Crespi d'Adda", "IT", None, None, 45.5933, 9.5383, "temple"),  # stage 2
    ("earlychristianmonumentsofraven", "Early Christian Monuments of Ravenna", "IT", None, None, 44.4204, 12.1962, "temple"),  # stage 2
    ("etruscannecropolisesofcerveter", "Etruscan Necropolises of Cerveteri and Tarquinia", "IT", None, None, 42.0068, 12.1019, "temple"),  # stage 2
    ("ferraracityoftherenaissanceand", "Ferrara, City of the Renaissance, and its Po Delta", "IT", None, None, 44.8378, 11.6194, "peak"),  # stage 2
    ("genoailestradenuoveiandthesyst", "Genoa: <i>Le Strade Nuove</i> and the system of the<i> Palazzi dei Rolli</i>", "IT", None, "Genoa", 44.4122, 8.9311, "temple"),  # stage 2
    ("historiccentreofsiena", "Historic Centre of Siena", "IT", None, None, 43.3186, 11.3317, "temple"),  # stage 2
    ("historiccentreofurbino", "Historic Centre of Urbino", "IT", None, None, 43.7250, 12.6333, "temple"),  # stage 2
    ("historiccentreofthecityofpienz", "Historic Centre of the City of Pienza", "IT", None, None, 43.0769, 11.6786, "temple"),  # stage 2
    ("isoleeolieaeolianislands", "Isole Eolie (Aeolian Islands)", "IT", None, None, 38.4879, 14.9456, "peak"),  # stage 2
    ("latebaroquetownsofthevaldinoto", "Late Baroque Towns of the Val di Noto (South-Eastern Sicily)", "IT", None, None, 36.8932, 15.0689, "temple"),  # stage 2
    ("longobardsinitalyplacesofthepo", "Longobards in Italy. Places of the Power (568-774 A.D.)", "IT", None, None, 46.0942, 13.4331, "temple"),  # stage 2
    ("mantuaandsabbioneta", "Mantua and Sabbioneta", "IT", None, None, 45.1594, 10.7944, "temple"),  # stage 2
    ("medicivillasandgardensintuscan", "Medici Villas and Gardens in Tuscany", "IT", None, "Florence", 43.8578, 11.3042, "temple"),  # stage 2
    ("rockdrawingsinvalcamonica", "Rock Drawings in Valcamonica", "IT", None, None, 45.9571, 10.2973, "temple"),  # stage 2
    ("sunuraxidibarumini", "Su Nuraxi di Barumini", "IT", None, None, 39.7058, 8.9914, "temple"),  # stage 2
    ("syracuseandtherockynecropoliso", "Syracuse and the Rocky Necropolis of Pantalica", "IT", None, None, 37.0594, 15.2931, "temple"),  # stage 2
    ("thedolomites", "The Dolomites", "IT", None, None, 46.6131, 12.1631, "temple"),  # stage 2
    ("thesassiandtheparkoftherupestr", "The Sassi and the Park of the Rupestrian Churches of Matera", "IT", None, "Matera", 40.6664, 16.6103, "temple"),  # stage 2
    ("valdorcia", "Val d'Orcia", "IT", None, None, 43.0667, 11.5500, "temple"),  # stage 2
    ("villaadrianativoli", "Villa Adriana (Tivoli)", "IT", None, "Rome", 41.9442, 12.7720, "temple"),  # stage 2
    ("villaromanadelcasale", "Villa Romana del Casale", "IT", None, None, 37.3661, 14.3342, "temple"),  # stage 2
    ("vineyardlandscapeofpiedmontlan", "Vineyard Landscape of Piedmont: Langhe-Roero and Monferrato", "IT", None, None, 44.6086, 7.9636, "peak"),  # stage 2
    ("baptismsitebethanybeyondthejor", "Baptism Site “Bethany Beyond the Jordan” (Al-Maghtas)", "JO", None, None, 31.8372, 35.5528, "temple"),  # stage 2
    ("quseiramra", "Quseir Amra", "JO", None, None, 31.8019, 36.5858, "temple"),  # stage 2
    ("umerrasaskastrommefaa", "Um er-Rasas (Kastrom Mefa'a)", "JO", None, None, 31.5017, 35.9206, "temple"),  # stage 2
    ("wadirumprotectedarea", "Wadi Rum Protected Area", "JO", None, None, 29.6397, 35.4339, "temple"),  # stage 2
    ("buddhistmonumentsinthehoryujia", "Buddhist Monuments in the Horyu-ji Area", "JP", None, "Nara", 34.6167, 135.7333, "temple"),  # stage 2
    ("hiraizumitemplesgardensandarch", "Hiraizumi – Temples, Gardens and Archaeological Sites Representing the Buddhist Pure Land", "JP", None, None, 39.0011, 141.1078, "temple"),  # stage 2
    ("historicvillagesofshirakawagoa", "Historic Villages of Shirakawa-go and Gokayama", "JP", None, None, 36.4000, 136.8833, "temple"),  # stage 2
    ("iwamiginzansilvermineanditscul", "Iwami Ginzan Silver Mine and its Cultural Landscape", "JP", None, None, 35.1128, 132.4350, "peak"),  # stage 2
    ("ogasawaraislands", "Ogasawara Islands", "JP", None, None, 27.7183, 142.0997, "peak"),  # stage 2
    ("sacredsitesandpilgrimageroutes", "Sacred Sites and Pilgrimage Routes in the Kii Mountain Range", "JP", None, None, 33.8369, 135.7764, "peak"),  # stage 2
    ("shirakamisanchi", "Shirakami-Sanchi", "JP", None, None, 40.4700, 140.1300, "temple"),  # stage 2
    ("shiretoko", "Shiretoko", "JP", None, None, 43.9494, 144.9658, "temple"),  # stage 2
    ("shrinesandtemplesofnikko", "Shrines and Temples of Nikko", "JP", None, None, 36.7475, 139.6106, "temple"),  # stage 2
    ("sitesofjapansmeijiindustrialre", "Sites of Japan’s Meiji Industrial Revolution: Iron and Steel, Shipbuilding and Coal Mining", "JP", None, None, 34.4306, 131.4122, "temple"),  # stage 2
    ("tomiokasilkmillandrelatedsites", "Tomioka Silk Mill and Related Sites", "JP", None, "Takasaki", 36.2553, 138.8878, "temple"),  # stage 2
    ("yakushima", "Yakushima", "JP", None, None, 30.3333, 130.5333, "temple"),  # stage 2
    ("kenyalakesysteminthegreatriftv", "Kenya Lake System in the Great Rift Valley", "KE", None, "Nakuru", -0.4425, 36.2400, "peak"),  # stage 2
    ("laketurkananationalparks", "Lake Turkana National Parks", "KE", None, None, 3.0513, 36.5037, "peak"),  # stage 2
    ("lamuoldtown", "Lamu Old Town", "KE", None, None, -2.2844, 40.8525, "temple"),  # stage 2
    ("sacredmijikendakayaforests", "Sacred Mijikenda Kaya Forests", "KE", None, "Mombasa", -3.9319, 39.5961, "peak"),  # stage 2
    ("templeofpreahvihear", "Temple of Preah Vihear", "KH", None, None, 14.3883, 104.6839, "temple"),  # stage 2
    ("baekjehistoricareas", "Baekje Historic Areas", "KR", None, "Sejong", 36.4619, 127.1272, "temple"),  # stage 2
    ("gyeongjuhistoricareas", "Gyeongju Historic Areas", "KR", None, None, 35.7889, 129.2267, "temple"),  # stage 2
    ("haeinsatemplejanggyeongpanjeon", "Haeinsa Temple Janggyeong Panjeon, the Depositories for the <I>Tripitaka Koreana</I> Woodblocks", "KR", None, None, 35.8000, 128.1000, "temple"),  # stage 2
    ("historicvillagesofkoreahahoean", "Historic Villages of Korea: Hahoe and Yangdong", "KR", None, None, 36.5392, 128.5167, "temple"),  # stage 2
    ("hwaseongfortress", "Hwaseong Fortress", "KR", None, "Suwon", 37.2722, 127.0083, "dome"),  # stage 2
    ("jejuvolcanicislandandlavatubes", "Jeju Volcanic Island and Lava Tubes", "KR", None, "Jeju City", 33.4689, 126.7203, "peak"),  # stage 2
    ("namhansanseong", "Namhansanseong", "KR", None, "Seoul", 37.4789, 127.1811, "temple"),  # stage 2
    ("royaltombsofthejoseondynasty", "Royal Tombs of the Joseon Dynasty", "KR", None, None, 37.1972, 128.4528, "temple"),  # stage 2
    ("seokguramgrottoandbulguksatemp", "Seokguram Grotto and Bulguksa Temple", "KR", None, None, 35.7833, 129.3500, "temple"),  # stage 2
    ("vatphouandassociatedancientset", "Vat Phou and Associated Ancient Settlements within the Champasak Cultural Landscape", "LA", None, None, 14.8483, 105.8222, "peak"),  # stage 2
    ("anjar", "Anjar", "LB", None, None, 33.7258, 35.9297, "temple"),  # stage 2
    ("baalbek", "Baalbek", "LB", None, None, 34.0071, 36.2049, "temple"),  # stage 2
    ("byblos", "Byblos", "LB", None, None, 34.1192, 35.6475, "temple"),  # stage 2
    ("ouadiqadishatheholyvalleyandth", "Ouadi Qadisha (the Holy Valley) and the Forest of the Cedars of God (Horsh Arz el-Rab)", "LB", None, None, 34.2433, 36.0489, "peak"),  # stage 2
    ("tyre", "Tyre", "LB", None, None, 33.2719, 35.1944, "temple"),  # stage 2
    ("ancientcityofpolonnaruwa", "Ancient City of Polonnaruwa", "LK", None, None, 7.9158, 81.0006, "temple"),  # stage 2
    ("centralhighlandsofsrilanka", "Central Highlands of Sri Lanka", "LK", None, None, 7.4524, 80.8021, "temple"),  # stage 2
    ("goldentempleofdambulla", "Golden Temple of Dambulla", "LK", None, None, 7.8567, 80.6492, "temple"),  # stage 2
    ("sacredcityofanuradhapura", "Sacred City of Anuradhapura", "LK", None, None, 8.3333, 80.3833, "temple"),  # stage 2
    ("sacredcityofkandy", "Sacred City of Kandy", "LK", None, None, 7.2936, 80.6403, "temple"),  # stage 2
    ("sinharajaforestreserve", "Sinharaja Forest Reserve", "LK", None, None, 6.4167, 80.5000, "peak"),  # stage 2
    ("archaeologicalsiteofvolubilis", "Archaeological Site of Volubilis", "MA", None, "Meknes", 34.0739, -5.5569, "temple"),  # stage 2
    ("historiccityofmeknes", "Historic City of Meknes", "MA", None, "Meknes", 33.8833, -5.5583, "temple"),  # stage 2
    ("ksarofaitbenhaddou", "Ksar of Ait-Ben-Haddou", "MA", None, None, 31.0472, -7.1289, "temple"),  # stage 2
    ("medinaofessaouiraformerlymogad", "Medina of Essaouira (formerly Mogador)", "MA", None, None, 31.5167, -9.7694, "temple"),  # stage 2
    ("medinaoftetouanformerlyknownas", "Medina of Tétouan (formerly known as Titawin)", "MA", None, "Tétouan", 35.5708, -5.3667, "temple"),  # stage 2
    ("portuguesecityofmazaganeljadid", "Portuguese City of Mazagan (El Jadida)", "MA", None, None, 33.2567, -8.5019, "temple"),  # stage 2
    ("durmitornationalpark", "Durmitor National Park", "ME", None, None, 43.1330, 19.0166, "peak"),  # stage 2
    ("rainforestsoftheatsinanana", "Rainforests of the Atsinanana", "MG", None, None, -14.4597, 49.7025, "peak"),  # stage 2
    ("tsingydebemarahastrictnaturere", "Tsingy de Bemaraha Strict Nature Reserve", "MG", None, None, -18.6667, 44.7500, "peak"),  # stage 2
    ("naturalandculturalheritageofth", "Natural and Cultural Heritage of the Ohrid region", "MK", None, None, 41.1181, 20.8133, "temple"),  # stage 2
    ("pyuancientcities", "Pyu Ancient Cities", "MM", None, None, 22.4700, 95.8186, "temple"),  # stage 2
    ("agavelandscapeandancientindust", "Agave Landscape and Ancient Industrial Facilities of Tequila", "MX", None, None, 20.8631, -103.7786, "peak"),  # stage 2
    ("ancientmayacityandprotectedtro", "Ancient Maya City and Protected Tropical Forests of Calakmul, Campeche", "MX", None, None, 18.0530, -89.7373, "peak"),  # stage 2
    ("aqueductofpadretemblequehydrau", "Aqueduct of Padre Tembleque Hydraulic System", "MX", None, None, 19.8353, -98.6626, "temple"),  # stage 2
    ("archaeologicalmonumentszoneofx", "Archaeological Monuments Zone of Xochicalco", "MX", None, "Cuernavaca", 18.8103, -99.2750, "temple"),  # stage 2
    ("archaeologicalzoneofpaquimecas", "Archaeological Zone of Paquimé, Casas Grandes", "MX", None, None, 30.3758, -107.9556, "temple"),  # stage 2
    ("archipielagoderevillagigedo", "Archipiélago de Revillagigedo", "MX", None, None, 18.7881, -110.9753, "temple"),  # stage 2
    ("caminorealdetierraadentro", "Camino Real de Tierra Adentro", "MX", None, None, 22.6081, -102.3792, "temple"),  # stage 2
    ("centraluniversitycitycampusoft", "Central University City Campus of the <i>Universidad Nacional Autónoma de México</i> (UNAM)", "MX", None, "Mexico City", 19.3322, -99.1881, "temple"),  # stage 2
    ("earliest16thcenturymonasteries", "Earliest 16th-Century Monasteries on the Slopes of Popocatepetl", "MX", None, None, 18.9347, -98.8978, "temple"),  # stage 2
    ("elpinacateandgrandesiertodealt", "El Pinacate and Gran Desierto de Altar Biosphere Reserve", "MX", None, None, 32.0000, -113.9167, "peak"),  # stage 2
    ("eltajinprehispaniccity", "El Tajin, Pre-Hispanic City", "MX", None, None, 20.4764, -97.3775, "temple"),  # stage 2
    ("franciscanmissionsinthesierrag", "Franciscan Missions in the Sierra Gorda of Querétaro", "MX", None, None, 21.2044, -99.4641, "temple"),  # stage 2
    ("historiccentreofmorelia", "Historic Centre of Morelia", "MX", None, "Morelia", 19.7044, -101.1917, "temple"),  # stage 2
    ("historiccentreofzacatecas", "Historic Centre of Zacatecas", "MX", None, None, 22.7667, -102.5556, "temple"),  # stage 2
    ("historicfortifiedtownofcampech", "Historic Fortified Town of Campeche", "MX", None, None, 19.8464, -90.5372, "dome"),  # stage 2
    ("historicmonumentszoneoftlacota", "Historic Monuments Zone of Tlacotalpan", "MX", None, None, 18.6083, -95.6583, "temple"),  # stage 2
    ("historictownofguanajuatoandadj", "Historic Town of Guanajuato and Adjacent Mines", "MX", None, None, 21.0169, -101.2556, "temple"),  # stage 2
    ("islandsandprotectedareasoftheg", "Islands and Protected Areas of the Gulf of California", "MX", None, None, 27.6267, -112.5458, "peak"),  # stage 2
    ("monarchbutterflybiospherereser", "Monarch Butterfly Biosphere Reserve", "MX", None, None, 19.6064, -100.2417, "peak"),  # stage 2
    ("prehispanictownofuxmal", "Pre-Hispanic Town of Uxmal", "MX", None, None, 20.3617, -89.7703, "temple"),  # stage 2
    ("prehistoriccavesofyagulandmitl", "Prehistoric Caves of Yagul and Mitla in the Central Valley of Oaxaca", "MX", None, None, 16.9508, -96.4211, "peak"),  # stage 2
    ("protectivetownofsanmiguelandth", "Protective town of San Miguel and the Sanctuary of Jesús Nazareno de Atotonilco", "MX", None, None, 20.9144, -100.7464, "temple"),  # stage 2
    ("rockpaintingsofthesierradesanf", "Rock Paintings of the Sierra de San Francisco", "MX", None, None, 27.6556, -112.9161, "temple"),  # stage 2
    ("siankaan", "Sian Ka'an", "MX", None, None, 19.3833, -87.7917, "temple"),  # stage 2
    ("whalesanctuaryofelvizcaino", "Whale Sanctuary of El Vizcaino", "MX", None, None, 27.7922, -114.2278, "temple"),  # stage 2
    ("archaeologicalheritageofthelen", "Archaeological Heritage of the Lenggong Valley", "MY", None, None, 5.0679, 100.9723, "peak"),  # stage 2
    ("gunungmulunationalpark", "Gunung Mulu National Park", "MY", None, None, 4.1333, 114.9167, "peak"),  # stage 2
    ("kinabalupark", "Kinabalu Park", "MY", None, None, 6.2500, 116.5000, "temple"),  # stage 2
    ("melakaandgeorgetownhistoriccit", "Melaka and George Town, Historic Cities of the Straits of Malacca", "MY", None, "Kota Kuala Muda", 5.4214, 100.3458, "temple"),  # stage 2
    ("namibsandsea", "Namib Sand Sea", "NA", None, None, -24.8853, 15.4078, "temple"),  # stage 2
    ("twyfelfonteinoruiaes", "Twyfelfontein or /Ui-//aes", "NA", None, None, -20.5956, 14.3726, "temple"),  # stage 2
    ("leoncathedral", "León Cathedral", "NI", None, None, 12.4350, -86.8781, "temple"),  # stage 2
    ("ruinsofleonviejo", "Ruins of León Viejo", "NI", None, None, 12.3972, -86.6103, "temple"),  # stage 2
    ("droogmakerijdebeemsterbeemster", "Droogmakerij de Beemster (Beemster Polder)", "NL", None, "Zaandam", 52.5489, 4.9111, "temple"),  # stage 2
    ("historicareaofwillemstadinnerc", "Historic Area of Willemstad, Inner City and Harbour, Curaçao", "NL", None, None, 12.1019, -68.9022, "temple"),  # stage 2
    ("irdfwoudagemaaldfwoudasteampum", "Ir.D.F. Woudagemaal (D.F. Wouda Steam Pumping Station)", "NL", None, None, 52.8458, 5.6789, "temple"),  # stage 2
    ("schoklandandsurroundings", "Schokland and Surroundings", "NL", None, "Giethoorn", 52.6386, 5.7717, "temple"),  # stage 2
    ("rjukannotoddenindustrialherita", "Rjukan-Notodden Industrial Heritage Site", "NO", None, None, 59.8786, 8.5936, "temple"),  # stage 2
    ("rockartofalta", "Rock Art of Alta", "NO", None, None, 69.9500, 23.1833, "temple"),  # stage 2
    ("rrosminingtownandthecircumfere", "Røros Mining Town and the Circumference", "NO", None, None, 62.5739, 11.3856, "temple"),  # stage 2
    ("urnesstavechurch", "Urnes Stave Church", "NO", None, None, 61.3000, 7.3333, "temple"),  # stage 2
    ("vegayanthevegaarchipelago", "Vegaøyan -- The Vega Archipelago", "NO", None, None, 65.6167, 11.7500, "temple"),  # stage 2
    ("chitwannationalpark", "Chitwan National Park", "NP", None, "Bharatpur", 27.5000, 84.3333, "peak"),  # stage 2
    ("lumbinithebirthplaceofthelordb", "Lumbini, the Birthplace of the Lord Buddha", "NP", None, None, 27.4689, 83.2761, "temple"),  # stage 2
    ("newzealandsubantarcticislands", "New Zealand Sub-Antarctic Islands", "NZ", None, None, -50.7500, 166.1044, "peak"),  # stage 2
    ("tewahipounamusouthwestnewzeala", "Te Wahipounamu – South West New Zealand", "NZ", None, None, -45.0360, 167.3196, "temple"),  # stage 2
    ("tongarironationalpark", "Tongariro National Park", "NZ", None, None, -39.2908, 175.5622, "peak"),  # stage 2
    ("iaflajiirrigationsystemsofoman", "<i>Aflaj</i> Irrigation Systems of Oman", "OM", None, None, 22.9989, 57.5361, "temple"),  # stage 2
    ("archaeologicalsitesofbatalkhut", "Archaeological Sites of Bat, Al-Khutm and Al-Ayn", "OM", None, None, 23.2699, 56.7450, "temple"),  # stage 2
    ("bahlafort", "Bahla Fort", "OM", None, None, 22.9642, 57.3011, "dome"),  # stage 2
    ("landoffrankincense", "Land of Frankincense", "OM", None, None, 18.2533, 53.6476, "temple"),  # stage 2
    ("coibanationalparkanditsspecial", "Coiba National Park and its Special Zone of Marine Protection", "PA", None, None, 7.4330, -81.7660, "peak"),  # stage 2
    ("dariennationalpark", "Darien National Park", "PA", None, None, 7.7361, -77.5472, "peak"),  # stage 2
    ("fortificationsonthecaribbeansi", "Fortifications on the Caribbean Side of Panama: Portobelo-San Lorenzo", "PA", None, None, 9.5539, -79.6558, "dome"),  # stage 2
    ("chanchanarchaeologicalzone", "Chan Chan Archaeological Zone", "PE", None, "Trujillo", -8.1000, -79.0833, "temple"),  # stage 2
    ("chavinarchaeologicalsite", "Chavin (Archaeological Site)", "PE", None, None, -9.5928, -77.1785, "temple"),  # stage 2
    ("huascarannationalpark", "Huascarán National Park", "PE", None, None, -9.3333, -77.4000, "peak"),  # stage 2
    ("linesandgeoglyphsofnascaandpal", "Lines and Geoglyphs of Nasca and Palpa", "PE", None, None, -14.7258, -75.1486, "temple"),  # stage 2
    ("manunationalpark", "Manú National Park", "PE", None, None, -12.2500, -71.7500, "peak"),  # stage 2
    ("rioabiseonationalpark", "Río Abiseo National Park", "PE", None, None, -7.7500, -77.2500, "peak"),  # stage 2
    ("sacredcityofcaralsupe", "Sacred City of Caral-Supe", "PE", None, None, -10.8917, -77.5214, "temple"),  # stage 2
    ("historiccityofvigan", "Historic City of Vigan", "PH", None, None, 17.5750, 120.3875, "temple"),  # stage 2
    ("mounthamiguitanrangewildlifesa", "Mount Hamiguitan Range Wildlife Sanctuary", "PH", None, None, 6.7172, 126.1734, "peak"),  # stage 2
    ("puertoprincesasubterraneanrive", "Puerto-Princesa Subterranean River National Park", "PH", None, None, 10.1667, 118.9167, "peak"),  # stage 2
    ("riceterracesofthephilippinecor", "Rice Terraces of the Philippine Cordilleras", "PH", None, None, 16.9339, 121.1367, "temple"),  # stage 2
    ("tubbatahareefsnaturalpark", "Tubbataha Reefs Natural Park", "PH", None, None, 8.9533, 119.8675, "peak"),  # stage 2
    ("archaeologicalruinsatmoenjodar", "Archaeological Ruins at Moenjodaro", "PK", None, None, 27.3292, 68.1389, "temple"),  # stage 2
    ("buddhistruinsoftakhtibahiandne", "Buddhist Ruins of Takht-i-Bahi and Neighbouring City Remains at Sahr-i-Bahlol", "PK", None, "Mardan", 34.3208, 71.9458, "temple"),  # stage 2
    ("historicalmonumentsatmaklithat", "Historical Monuments at Makli, Thatta", "PK", None, None, 24.7667, 67.9000, "temple"),  # stage 2
    ("rohtasfort", "Rohtas Fort", "PK", None, None, 32.9625, 73.5889, "dome"),  # stage 2
    ("taxila", "Taxila", "PK", None, "Islamabad", 33.7792, 72.8875, "temple"),  # stage 2
    ("auschwitzbirkenaubrsmallgerman", "Auschwitz Birkenau <br /><small>German Nazi Concentration and Extermination Camp (1940-1945)</small>", "PL", None, None, 50.0389, 19.1750, "temple"),  # stage 2
    ("kalwariazebrzydowskathemanneri", "Kalwaria Zebrzydowska: the Mannerist Architectural and Park Landscape Complex and Pilgrimage Park", "PL", None, None, 49.8667, 19.6667, "peak"),  # stage 2
    ("wieliczkaandbochniaroyalsaltmi", "Wieliczka and Bochnia Royal Salt Mines", "PL", None, "Kraków", 49.9792, 20.0639, "peak"),  # stage 2
    ("altodourowineregion", "Alto Douro Wine Region", "PT", None, None, 41.1017, -7.7989, "temple"),  # stage 2
    ("centralzoneofthetownofangradoh", "Central Zone of the Town of Angra do Heroismo in the Azores", "PT", None, None, 38.6550, -27.2200, "temple"),  # stage 2
    ("conventofchristintomar", "Convent of Christ in Tomar", "PT", None, None, 39.6047, -8.4175, "temple"),  # stage 2
    ("garrisonbordertownofelvasandit", "Garrison Border Town of Elvas and its Fortifications", "PT", None, None, 38.8806, -7.1633, "dome"),  # stage 2
    ("historiccentreofguimaraes", "Historic Centre of Guimarães", "PT", None, None, 41.4437, -8.2928, "temple"),  # stage 2
    ("historiccentreofevora", "Historic Centre of Évora", "PT", None, None, 38.5731, -7.9078, "temple"),  # stage 2
    ("landscapeofthepicoislandvineya", "Landscape of the Pico Island Vineyard Culture", "PT", None, None, 38.5134, -28.5412, "peak"),  # stage 2
    ("laurisilvaofmadeira", "Laurisilva of Madeira", "PT", None, None, 32.7667, -17.0000, "temple"),  # stage 2
    ("monasteryofalcobaca", "Monastery of Alcobaça", "PT", None, None, 39.5500, -8.9767, "temple"),  # stage 2
    ("monasteryofbatalha", "Monastery of Batalha", "PT", None, None, 39.6578, -8.8269, "temple"),  # stage 2
    ("universityofcoimbraaltaandsofi", "University of Coimbra – Alta and Sofia", "PT", None, None, 40.2078, -8.4258, "temple"),  # stage 2
    ("jesuitmissionsoflasantisimatri", "Jesuit Missions of La Santísima Trinidad de Paraná and Jesús de Tavarangue", "PY", None, None, -27.1333, -55.7000, "temple"),  # stage 2
    ("alzubaraharchaeologicalsite", "Al Zubarah Archaeological Site", "QA", None, None, 25.9781, 51.0297, "temple"),  # stage 2
    ("churchesofmoldavia", "Churches of Moldavia", "RO", None, None, 47.7783, 25.7128, "temple"),  # stage 2
    ("dacianfortressesoftheorastiemo", "Dacian Fortresses of the Orastie Mountains", "RO", None, None, 45.6231, 23.3119, "dome"),  # stage 2
    ("danubedelta", "Danube Delta", "RO", None, None, 45.0833, 29.5000, "peak"),  # stage 2
    ("monasteryofhorezu", "Monastery of Horezu", "RO", None, None, 45.1833, 24.0167, "temple"),  # stage 2
    ("villageswithfortifiedchurchesi", "Villages with Fortified Churches in Transylvania", "RO", None, None, 46.1358, 24.7731, "temple"),  # stage 2
    ("gamzigradromulianapalaceofgale", "Gamzigrad-Romuliana, Palace of Galerius", "RS", None, None, 43.8993, 22.1861, "dome"),  # stage 2
    ("medievalmonumentsinkosovo", "Medieval Monuments in Kosovo", "RS", None, None, 42.6611, 20.2656, "temple"),  # stage 2
    ("studenicamonastery", "Studenica Monastery", "RS", None, None, 43.4861, 20.5367, "temple"),  # stage 2
    ("architecturalensembleofthetrin", "Architectural Ensemble of the Trinity Sergius Lavra in Sergiev Posad", "RU", None, None, 56.3103, 38.1312, "temple"),  # stage 2
    ("bolgarhistoricalandarchaeologi", "Bolgar Historical and Archaeological Complex", "RU", None, None, 54.9789, 49.0564, "temple"),  # stage 2
    ("centralsikhotealin", "Central Sikhote-Alin", "RU", None, None, 45.3333, 136.1667, "temple"),  # stage 2
    ("churchoftheascensionkolomensko", "Church of the Ascension, Kolomenskoye", "RU", None, "Moscow", 55.6556, 37.6739, "temple"),  # stage 2
    ("citadelancientcityandfortressb", "Citadel, Ancient City and Fortress Buildings of Derbent", "RU", None, None, 42.0530, 48.2972, "dome"),  # stage 2
    ("culturalandhistoricensembleoft", "Cultural and Historic Ensemble of the Solovetsky Islands", "RU", None, None, 65.0833, 35.6667, "peak"),  # stage 2
    ("ensembleoftheferapontovmonaste", "Ensemble of the Ferapontov Monastery", "RU", None, None, 59.9500, 38.5667, "temple"),  # stage 2
    ("goldenmountainsofaltai", "Golden Mountains of Altai", "RU", None, None, 50.4667, 86.0000, "peak"),  # stage 2
    ("historicmonumentsofnovgorodand", "Historic Monuments of Novgorod and Surroundings", "RU", None, None, 58.5333, 31.2833, "temple"),  # stage 2
    ("historicalcentreofthecityofyar", "Historical Centre of the City of Yaroslavl", "RU", None, "Yaroslavl", 57.6528, 39.8761, "temple"),  # stage 2
    ("kizhipogost", "Kizhi Pogost", "RU", None, None, 62.0714, 35.2275, "temple"),  # stage 2
    ("lakebaikalru", "Lake Baikal", "RU", None, None, 53.1736, 107.6625, "peak"),  # stage 2
    ("lenapillarsnaturepark", "Lena Pillars Nature Park", "RU", None, None, 60.6667, 127.0000, "peak"),  # stage 2
    ("naturalsystemofwrangelislandre", "Natural System of Wrangel Island Reserve", "RU", None, None, 71.1889, -179.7153, "peak"),  # stage 2
    ("putoranaplateau", "Putorana Plateau", "RU", None, None, 69.0469, 94.1581, "temple"),  # stage 2
    ("virginkomiforests", "Virgin Komi Forests", "RU", None, None, 63.6258, 58.9525, "peak"),  # stage 2
    ("volcanoesofkamchatka", "Volcanoes of Kamchatka", "RU", None, None, 56.3333, 158.5000, "peak"),  # stage 2
    ("westerncaucasus", "Western Caucasus", "RU", None, None, 44.0000, 40.0000, "temple"),  # stage 2
    ("whitemonumentsofvladimirandsuz", "White Monuments of Vladimir and Suzdal", "RU", None, "Vladimir", 56.1500, 40.4167, "temple"),  # stage 2
    ("alhijrarchaeologicalsitemadain", "Al-Hijr Archaeological Site (Madâin Sâlih)", "SA", None, None, 26.7836, 37.9550, "temple"),  # stage 2
    ("rockartinthehailregionofsaudia", "Rock Art in the Hail Region of Saudi Arabia", "SA", None, None, 28.0106, 40.9131, "temple"),  # stage 2
    ("agriculturallandscapeofsouther", "Agricultural Landscape of Southern Öland", "SE", None, None, 56.3250, 16.4833, "peak"),  # stage 2
    ("birkaandhovgarden", "Birka and Hovgården", "SE", None, None, 59.3351, 17.5426, "temple"),  # stage 2
    ("churchtownofgammelstadlulea", "Church Town of Gammelstad, Luleå", "SE", None, None, 65.6461, 22.0286, "temple"),  # stage 2
    ("decoratedfarmhousesofhalsingla", "Decorated Farmhouses of Hälsingland", "SE", None, None, 61.7072, 16.1958, "temple"),  # stage 2
    ("engelsbergironworks", "Engelsberg Ironworks", "SE", None, None, 59.9667, 16.0083, "temple"),  # stage 2
    ("grimetonradiostationvarberg", "Grimeton Radio Station, Varberg", "SE", None, None, 57.1000, 12.3833, "temple"),  # stage 2
    ("hanseatictownofvisby", "Hanseatic Town of Visby", "SE", None, None, 57.6417, 18.2958, "temple"),  # stage 2
    ("laponianarea", "Laponian Area", "SE", None, None, 67.3333, 17.5833, "temple"),  # stage 2
    ("miningareaofthegreatcoppermoun", "Mining Area of the Great Copper Mountain in Falun", "SE", None, None, 60.6047, 15.6308, "peak"),  # stage 2
    ("navalportofkarlskrona", "Naval Port of Karlskrona", "SE", None, None, 56.1667, 15.5833, "temple"),  # stage 2
    ("rockcarvingsintanum", "Rock Carvings in Tanum", "SE", None, None, 58.7011, 11.3411, "temple"),  # stage 2
    ("skocjancaves", "Škocjan Caves", "SI", None, None, 45.6667, 14.0000, "peak"),  # stage 2
    ("bardejovtownconservationreserv", "Bardejov Town Conservation Reserve", "SK", None, None, 49.2933, 21.2792, "peak"),  # stage 2
    ("historictownofbanskastiavnicaa", "Historic Town of Banská Štiavnica and the Technical Monuments in its Vicinity", "SK", None, None, 48.4611, 18.9000, "temple"),  # stage 2
    ("vlkolinec", "Vlkolínec", "SK", None, None, 49.0392, 19.2783, "temple"),  # stage 2
    ("woodenchurchesoftheslovakparto", "Wooden Churches of the Slovak part of the Carpathian Mountain Area", "SK", None, None, 49.3361, 19.5583, "temple"),  # stage 2
    ("sanmarinohistoriccentreandmoun", "San Marino Historic Centre and Mount Titano", "SM", None, None, 43.9328, 12.4519, "peak"),  # stage 2
    ("ancientcityofbosra", "Ancient City of Bosra", "SY", None, None, 32.5181, 36.4817, "temple"),  # stage 2
    ("ancientvillagesofnorthernsyria", "Ancient Villages of Northern Syria", "SY", None, None, 36.3342, 36.8442, "temple"),  # stage 2
    ("cracdeschevaliersandqalatsalah", "Crac des Chevaliers and Qal’at Salah El-Din", "SY", None, None, 34.7817, 36.2631, "temple"),  # stage 2
    ("siteofpalmyra", "Site of Palmyra", "SY", None, None, 34.5542, 38.2667, "temple"),  # stage 2
    ("banchiangarchaeologicalsite", "Ban Chiang Archaeological Site", "TH", None, None, 17.5486, 103.3583, "temple"),  # stage 2
    ("dongphayayenkhaoyaiforestcompl", "Dong Phayayen-Khao Yai Forest Complex", "TH", None, None, 14.3300, 102.0500, "peak"),  # stage 2
    ("historictownofsukhothaiandasso", "Historic Town of Sukhothai and Associated Historic Towns", "TH", None, None, 17.0072, 99.7897, "temple"),  # stage 2
    ("thungyaihuaikhakhaengwildlifes", "Thungyai-Huai Kha Khaeng Wildlife Sanctuaries", "TH", None, None, 15.3333, 98.9167, "temple"),  # stage 2
    ("amphitheatreofeljem", "Amphitheatre of El Jem", "TN", None, None, 35.2964, 10.7069, "arena"),  # stage 2
    ("archaeologicalsiteofcarthage", "Archaeological Site of Carthage", "TN", None, "Tunis", 36.8528, 10.3233, "temple"),  # stage 2
    ("douggathugga", "Dougga / Thugga", "TN", None, None, 36.4236, 9.2203, "temple"),  # stage 2
    ("ichkeulnationalpark", "Ichkeul National Park", "TN", None, None, 37.1636, 9.6747, "peak"),  # stage 2
    ("kairouan", "Kairouan", "TN", None, None, 35.6817, 10.1039, "temple"),  # stage 2
    ("medinaofsousse", "Medina of Sousse", "TN", None, None, 35.8278, 10.6386, "temple"),  # stage 2
    ("punictownofkerkuaneanditsnecro", "Punic Town of Kerkuane and its Necropolis", "TN", None, None, 36.9464, 11.0992, "temple"),  # stage 2
    ("archaeologicalsiteofani", "Archaeological Site of Ani", "TR", None, None, 40.5000, 43.5667, "temple"),  # stage 2
    ("archaeologicalsiteoftroy", "Archaeological Site of Troy", "TR", None, None, 39.9564, 26.2390, "temple"),  # stage 2
    ("cityofsafranbolu", "City of Safranbolu", "TR", None, None, 41.2600, 32.6897, "temple"),  # stage 2
    ("hattushathehittitecapital", "Hattusha: the Hittite Capital", "TR", None, None, 40.0139, 34.6206, "temple"),  # stage 2
    ("neolithicsiteofcatalhoyuk", "Neolithic Site of Çatalhöyük", "TR", None, None, 37.6667, 32.8281, "temple"),  # stage 2
    ("pergamonanditsmultilayeredcult", "Pergamon and its Multi-Layered Cultural Landscape", "TR", None, None, 39.1258, 27.1800, "peak"),  # stage 2
    ("selimiyemosqueanditssocialcomp", "Selimiye Mosque and its Social Complex", "TR", None, None, 41.6778, 26.5594, "temple"),  # stage 2
    ("xanthosletoon", "Xanthos-Letoon", "TR", None, None, 36.3350, 29.3203, "temple"),  # stage 2
    ("kondoarockartsites", "Kondoa Rock-Art Sites", "TZ", None, None, -4.7244, 35.8339, "temple"),  # stage 2
    ("ruinsofkilwakisiwaniandruinsof", "Ruins of Kilwa Kisiwani and Ruins of Songo Mnara", "TZ", None, None, -8.9578, 39.5228, "temple"),  # stage 2
    ("selousgamereserve", "Selous Game Reserve", "TZ", None, None, -9.0000, 37.4000, "peak"),  # stage 2
    ("serengetinationalpark", "Serengeti National Park", "TZ", None, None, -2.3333, 34.5667, "peak"),  # stage 2
    ("ancientcityoftauricchersonesea", "Ancient City of Tauric Chersonese and its Chora", "UA", None, "Sevastopol", 44.6108, 33.4914, "temple"),  # stage 2
    ("lvivtheensembleofthehistoricce", "L'viv – the Ensemble of the Historic Centre", "UA", None, "Lviv", 49.8416, 24.0320, "temple"),  # stage 2
    ("residenceofbukoviniananddalmat", "Residence of Bukovinian and Dalmatian Metropolitans", "UA", None, "Chernivtsi", 48.2967, 25.9247, "temple"),  # stage 2
    ("cahokiamoundsstatehistoricsite", "Cahokia Mounds State Historic Site", "US", None, "St. Louis", 38.6586, -90.0614, "temple"),  # stage 2
    ("carlsbadcavernsnationalpark", "Carlsbad Caverns National Park", "US", None, None, 32.1667, -104.3833, "peak"),  # stage 2
    ("chacoculture", "Chaco Culture", "US", None, None, 36.0638, -107.9708, "temple"),  # stage 2
    ("evergladesnationalpark", "Everglades National Park", "US", None, None, 25.5544, -80.9964, "peak"),  # stage 2
    ("hawaiivolcanoesnationalpark", "Hawaii Volcanoes National Park", "US", None, None, 19.4008, -155.1236, "peak"),  # stage 2
    ("lafortalezaandsanjuannationalh", "La Fortaleza and San Juan National Historic Site in Puerto Rico", "US", None, None, 18.4667, -66.1250, "dome"),  # stage 2
    ("monumentalearthworksofpovertyp", "Monumental Earthworks of Poverty Point", "US", None, None, 32.6369, -91.4064, "temple"),  # stage 2
    ("olympicnationalpark", "Olympic National Park", "US", None, None, 47.7483, -123.4489, "peak"),  # stage 2
    ("redwoodnationalandstateparks", "Redwood National and State Parks", "US", None, None, 41.3739, -123.9981, "temple"),  # stage 2
    ("sanantoniomissions", "San Antonio Missions", "US", None, "San Antonio", 29.3281, -98.4600, "temple"),  # stage 2
    ("taospueblo", "Taos Pueblo", "US", None, None, 36.4389, -105.5417, "temple"),  # stage 2
    ("fraybentosindustriallandscape", "Fray Bentos Industrial Landscape", "UY", None, None, -33.1178, -58.3317, "peak"),  # stage 2
    ("historicquarterofthecityofcolo", "Historic Quarter of the City of Colonia del Sacramento", "UY", None, None, -34.4678, -57.8533, "temple"),  # stage 2
    ("canaimanationalpark", "Canaima National Park", "VE", None, None, 5.3333, -61.5000, "peak"),  # stage 2
    ("coroanditsport", "Coro and its Port", "VE", None, None, 11.4000, -69.6833, "temple"),  # stage 2
    ("citadelofthehodynasty", "Citadel of the Ho Dynasty", "VN", None, None, 20.0781, 105.6047, "dome"),  # stage 2
    ("mysonsanctuary", "My Son Sanctuary", "VN", None, None, 15.5167, 108.5667, "temple"),  # stage 2
    ("phongnhakebangnationalpark", "Phong Nha-Ke Bang National Park", "VN", None, None, 17.5372, 106.1513, "peak"),  # stage 2
    ("tranganlandscapecomplex", "Trang An Landscape Complex", "VN", None, None, 20.2567, 105.8964, "peak"),  # stage 2
    ("fossilhominidsitesofsouthafric", "Fossil Hominid Sites of South Africa", "ZA", None, None, -24.1586, 29.1769, "temple"),  # stage 2
    ("mapungubweculturallandscape", "Mapungubwe Cultural Landscape", "ZA", None, None, -22.1925, 29.2389, "peak"),  # stage 2
    ("richtersveldculturalandbotanic", "Richtersveld Cultural and Botanical Landscape", "ZA", None, None, -28.6000, 17.2039, "peak"),  # stage 2
    ("vredefortdome", "Vredefort Dome", "ZA", None, None, -26.8600, 27.2600, "dome"),  # stage 2
    ("isimangalisowetlandpark", "iSimangaliso Wetland Park", "ZA", None, None, -27.8389, 32.5500, "peak"),  # stage 2
    ("greatzimbabwenationalmonument", "Great Zimbabwe National Monument", "ZW", None, None, -20.2833, 30.9333, "temple"),  # stage 2
    ("khamiruinsnationalmonument", "Khami Ruins National Monument", "ZW", None, "Bulawayo", -20.1583, 28.3767, "temple"),  # stage 2
    ("manapoolsnationalparksapiandch", "Mana Pools National Park, Sapi and Chewore Safari Areas", "ZW", None, None, -15.8194, 29.4081, "peak"),  # stage 2
    ("matobohills", "Matobo Hills", "ZW", None, None, -20.5000, 28.5000, "temple"),  # stage 2
    ("jostedalsbreen", "Jostedalsbreen", "NO", None, None, 61.7106, 6.9242, "peak"),  # stage 2
    ("penedageres", "Peneda-Gerês", "PT", None, None, 41.7291, -8.1622, "peak"),  # stage 2
    ("kluanenationalparkreserveofcan", "Kluane National Park Reserve Of Canada", "CA", None, None, 60.7500, -139.5000, "peak"),  # stage 2
]

# Capital city per country (the city string exactly as used in CATALOG).
# The generator flags every entry in a capital city with `capital: true`;
# the display selector seats a capital's representative first and promotes
# it one tier gate early, so a capital is never crowded out (owner,
# Nov 28 2026). Countries whose capital has no catalog entry yet are
# listed anyway: the flag lights up when one is added.
CAPITAL_CITY = {
    "NL": "Amsterdam", "BE": "Brussels", "LU": "Luxembourg", "FR": "Paris",
    "DE": "Berlin", "GB": "London", "IE": "Dublin", "PT": "Lisbon",
    "ES": "Madrid", "IT": "Rome", "AT": "Vienna", "CH": "Bern",
    "PL": "Warsaw", "CZ": "Prague", "HU": "Budapest", "HR": "Zagreb",
    "GR": "Athens", "DK": "Copenhagen", "SE": "Stockholm", "FI": "Helsinki",
    "NO": "Oslo", "IS": "Reykjavík", "LV": "Riga", "EE": "Tallinn",
    "LT": "Vilnius", "SK": "Bratislava", "SI": "Ljubljana", "RO": "Bucharest",
    "BG": "Sofia", "RS": "Belgrade", "BA": "Sarajevo", "UA": "Kyiv",
    "RU": "Moscow", "TR": "Ankara", "EG": "Cairo", "MA": "Rabat",
    "KE": "Nairobi", "ET": "Addis Ababa", "AE": "Abu Dhabi",
    "IL": "Jerusalem", "JO": "Amman", "QA": "Doha", "OM": "Muscat",
    "SA": "Riyadh", "IR": "Tehran", "IQ": "Baghdad", "SY": "Damascus",
    "IN": "New Delhi", "NP": "Kathmandu", "PK": "Islamabad",
    "CN": "Beijing", "JP": "Tokyo", "KR": "Seoul", "TW": "Taipei",
    "KH": "Phnom Penh", "TH": "Bangkok", "VN": "Hanoi", "ID": "Jakarta",
    "MY": "Kuala Lumpur", "SG": "Singapore", "PH": "Manila",
    "US": "Washington", "CA": "Ottawa", "MX": "Mexico City",
    "GT": "Guatemala City", "PA": "Panama City", "CU": "Havana",
    "BR": "Brasília", "PE": "Lima", "AR": "Buenos Aires", "CL": "Santiago",
    "EC": "Quito", "CO": "Bogotá", "UY": "Montevideo", "VE": "Caracas",
    "AU": "Canberra", "NZ": "Wellington",
}
