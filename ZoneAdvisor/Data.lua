-- ZoneAdvisor data. Levels and skill brackets follow common Classic leveling guides:
-- they are approximate and meant to be edited. Keys are UiMap IDs (language independent).
-- f = faction restriction: "A" Alliance, "H" Horde, nil both.

ZA_Zones = {
    [1429] = { name = "Elwynn Forest", min = 1, max = 10, f = "A" },
    [1426] = { name = "Dun Morogh", min = 1, max = 10, f = "A" },
    [1438] = { name = "Teldrassil", min = 1, max = 10, f = "A" },
    [1411] = { name = "Durotar", min = 1, max = 10, f = "H" },
    [1412] = { name = "Mulgore", min = 1, max = 10, f = "H" },
    [1420] = { name = "Tirisfal Glades", min = 1, max = 10, f = "H" },
    [1436] = { name = "Westfall", min = 10, max = 20, f = "A" },
    [1432] = { name = "Loch Modan", min = 10, max = 20, f = "A" },
    [1439] = { name = "Darkshore", min = 10, max = 20, f = "A" },
    [1413] = { name = "The Barrens", min = 10, max = 25, f = "H" },
    [1421] = { name = "Silverpine Forest", min = 10, max = 20, f = "H" },
    [1433] = { name = "Redridge Mountains", min = 15, max = 25, f = "A" },
    [1431] = { name = "Duskwood", min = 18, max = 30, f = "A" },
    [1437] = { name = "Wetlands", min = 20, max = 30, f = "A" },
    [1440] = { name = "Ashenvale", min = 18, max = 30 },
    [1424] = { name = "Hillsbrad Foothills", min = 20, max = 30 },
    [1442] = { name = "Stonetalon Mountains", min = 15, max = 27 },
    [1441] = { name = "Thousand Needles", min = 25, max = 35 },
    [1417] = { name = "Arathi Highlands", min = 30, max = 40 },
    [1434] = { name = "Stranglethorn Vale", min = 30, max = 45 },
    [1416] = { name = "Alterac Mountains", min = 30, max = 40 },
    [1443] = { name = "Desolace", min = 30, max = 40 },
    [1418] = { name = "Badlands", min = 35, max = 45 },
    [1435] = { name = "Swamp of Sorrows", min = 35, max = 45 },
    [1445] = { name = "Dustwallow Marsh", min = 35, max = 45 },
    [1446] = { name = "Tanaris", min = 40, max = 50 },
    [1444] = { name = "Feralas", min = 40, max = 50 },
    [1425] = { name = "The Hinterlands", min = 40, max = 50 },
    [1427] = { name = "Searing Gorge", min = 43, max = 50 },
    [1447] = { name = "Azshara", min = 45, max = 55 },
    [1419] = { name = "Blasted Lands", min = 45, max = 55 },
    [1449] = { name = "Un'Goro Crater", min = 48, max = 55 },
    [1448] = { name = "Felwood", min = 48, max = 55 },
    [1428] = { name = "Burning Steppes", min = 50, max = 58 },
    [1422] = { name = "Western Plaguelands", min = 51, max = 58 },
    [1423] = { name = "Eastern Plaguelands", min = 53, max = 60 },
    [1452] = { name = "Winterspring", min = 53, max = 60 },
    [1451] = { name = "Silithus", min = 55, max = 60 },
}

-- Gathering: skill bracket {from, to (exclusive), {zone ids}}
ZA_Brackets = {
    mining = {
        { 1, 65, { 1429, 1426, 1411, 1412, 1420 } },                               -- Copper
        { 65, 125, { 1436, 1432, 1421, 1413, 1439 } },                             -- Tin
        { 125, 175, { 1424, 1440, 1442, 1441, 1417, 1437 } },                      -- Silver, Iron
        { 175, 230, { 1418, 1417, 1434, 1443, 1425, 1427 } },                      -- Gold, Mithril
        { 230, 301, { 1446, 1447, 1449, 1451, 1452, 1423, 1422, 1428, 1419 } },    -- Thorium
    },
    herbalism = {
        { 1, 50, { 1429, 1426, 1438, 1411, 1412, 1420 } },
        { 50, 100, { 1436, 1432, 1439, 1421, 1413 } },
        { 100, 150, { 1433, 1431, 1440, 1442, 1437, 1424, 1413 } },
        { 150, 200, { 1424, 1417, 1434, 1435, 1440, 1443, 1437, 1416 } },
        { 200, 250, { 1444, 1425, 1446, 1435, 1447, 1445 } },
        { 250, 301, { 1449, 1451, 1452, 1448, 1423, 1422, 1447, 1428 } },
    },
}

-- Fishing: zone fishing difficulty by skill
ZA_Brackets.fishing = {
    { 1, 75, { 1429, 1426, 1438, 1411, 1412, 1420 } },
    { 75, 150, { 1436, 1432, 1439, 1421, 1413, 1433 } },
    { 150, 225, { 1431, 1437, 1440, 1424, 1442, 1441, 1417, 1445, 1443, 1435 } },
    { 225, 301, { 1434, 1446, 1444, 1425, 1447, 1449, 1452, 1448 } },
}

-- profession skill line ID -> key (language independent)
-- zoneless = skill does not depend on where you are (shown grey with an explanation)
ZA_Professions = {
    [186] = { key = "mining", icon = "Interface\\Icons\\Trade_Mining" },
    [182] = { key = "herbalism", icon = "Interface\\Icons\\Trade_Herbalism" },
    [393] = { key = "skinning", icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01" },
    [356] = { key = "fishing", icon = "Interface\\Icons\\Trade_Fishing" },
    [185] = { key = "cooking", zoneless = true, icon = "Interface\\Icons\\INV_Misc_Food_15" },
    [129] = { key = "firstaid", zoneless = true, icon = "Interface\\Icons\\Spell_Holy_SealOfSalvation" },
}

-- Crafting professions: no zone needed, but showing them keeps the panel complete
ZA_ZonelessNote = {
    cooking = "Cooking does not depend on a zone: skill comes from recipes and ingredients.",
    firstaid = "First Aid does not depend on a zone: craft bandages from cloth.",
}
