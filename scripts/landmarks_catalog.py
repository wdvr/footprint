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
  keep it sparse (stage 1: 96 of 393).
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
    ("montecarlo", "Monte Carlo Casino", "MC", None, "Monte Carlo", 43.7391, 7.4280, "temple"),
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
    ("giantscauseway", "Giant's Causeway", "GB", None, None, 55.2408, -6.5116, "peak"),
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
    ("victoriafalls", "Victoria Falls", "ZW", None, None, -17.9244, 25.8572, "peak"),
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
    ("everest", "Mount Everest", "NP", None, None, 27.9881, 86.9250, "peak"),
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
    ("victoriapeak", "Victoria Peak", "HK", None, "Hong Kong", 22.2759, 114.1455, "spire"),
    ("ruinsofstpaul", "Ruins of St Paul's", "MO", None, "Macau", 22.1977, 113.5408, "temple"),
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
    ("greatbarrierreef", "Great Barrier Reef", "AU", None, None, -18.2871, 147.6992, "sails"),
    ("flindersstreet", "Flinders Street Station", "AU", "VIC", "Melbourne", -37.8183, 144.9671, "clockTower"),
    ("storybridge", "Story Bridge", "AU", "QLD", "Brisbane", -27.4636, 153.0358, "bridge"),
    ("threesisters", "Three Sisters", "AU", "NSW", "Katoomba", -33.7359, 150.3143, "peak"),
    ("skytower", "Sky Tower", "NZ", None, "Auckland", -36.8485, 174.7622, "spire"),
    ("hobbiton", "Hobbiton", "NZ", None, "Matamata", -37.8722, 175.6822, "gate"),
    ("mountcook", "Aoraki / Mount Cook", "NZ", None, None, -43.5950, 170.1420, "peak"),
    ("remarkables", "The Remarkables", "NZ", None, "Queenstown", -45.0350, 168.7380, "peak"),
]
