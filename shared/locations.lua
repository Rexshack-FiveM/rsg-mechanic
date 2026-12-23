-- Places from the game's own scripts (am_mp_auto_shop, towing, fm_content_auto_shop_delivery). Check them in game.

-- The Strawberry auto shop. The inside is a game interior that rsg-ipl loads; no MLO is needed.
Config.Workshop = {
    door = vector3(-147.07, -1342.05, 28.91),     -- on foot: jobs, duty, and the way in
    doorOut = vector4(-147.07, -1342.05, 28.91, 181.4), -- where somebody on foot comes out
    garage = vector3(-145.5, -1348.5, 28.7),      -- by car: the way in
    garageDistance = 9.0,
    bays = {                                      -- outside: service vehicles, and cars that come out
        vector4(-145.7606, -1346.8221, 28.7008, 179.2), vector4(-142.264, -1346.8312, 28.7035, 182.8),
        vector4(-139.0863, -1346.9342, 28.6597, 181.7), vector4(-151.0585, -1354.4122, 28.7813, 270.1),
    },
    radius = 35.0,                                -- metres around the garage that count as "at the workshop"
    interior = vector3(-1350.0, 160.0, -100.0),
    centre = vector3(-1345.0, 152.0, -98.0),      -- of the inside, with the radius that counts as inside
    insideRadius = 45.0,
    footIn = vector4(-1359.1136, 161.0891, -100.1944, 270.0),
    exit = vector3(-1361.5, 160.86, -100.1),      -- inside, in front of the shutter: the way out, on foot or by car
    board = vector3(-1350.77, 162.80, -100.19),   -- inside, next to the lift: take a workshop car
    lift = vector4(-1353.0575, 165.8503, -99.8085, 180.0),
    floor = {                                     -- parking places inside
        vector4(-1341.5, 156.0, -99.6944, 160.0), vector4(-1337.5, 156.0, -99.6944, 160.0), vector4(-1333.5, 156.0, -99.6944, 160.0),
        vector4(-1329.5, 156.0, -99.6944, 160.0), vector4(-1326.0, 149.0, -99.6944, 90.0), vector4(-1325.5, 142.0, -99.6944, 20.0),
        vector4(-1329.5, 142.0, -99.6944, 20.0), vector4(-1333.5, 142.0, -99.6944, 20.0), vector4(-1337.5, 142.0, -99.6944, 20.0),
        vector4(-1341.5, 142.0, -99.6944, 20.0),
    },
    maxLength = 7.0,                              -- metres; longer vehicles do not fit through the shutter
}

-- Where cars break down (x, y, z, heading).
Config.Spots = {
    vector4(123.999,-1081.6178,28.1919,180.5),
    vector4(-301.9741,-898.8075,30.0813,168.6),
    vector4(-359.0859,-965.5469,30.0701,145.4),
    vector4(4.5819,-1762.4952,28.2918,51.9),
    vector4(967.3045,-1873.7893,30.1425,41.2),
    vector4(-607.5065,-1216.3397,13.4082,131.5),
    vector4(432.3639,-619.0512,27.5112,263.5),
    vector4(-136.0945,-785.4554,31.4112,276.5),
    vector4(-32.488,-1354.8672,28.1676,90.8),
    vector4(220.6214,-852.1,29.1084,249.6),
    vector4(337.0184,-1156.9297,28.2919,270.3),
    vector4(953.1846,-2113.2559,29.5516,265.6),
    vector4(-88.9769,-2003.448,17.0168,352.6),
    vector4(211.0682,-791.7485,29.9,68.6),
    vector4(-327.4179,-1529.1274,26.5696,179.9),
    vector4(-596.5739,-889.578,24.4759,269.5),
    vector4(408.6235,-989.5519,28.2665,233.1),
    vector4(-310.2984,-686.4995,32.1219,269.6),
    vector4(-316.4254,-895.1236,30.0701,347.1),
    vector4(53.578,-1417.2264,28.3517,224.9),
}

-- Where the owners of workshop cars live.
Config.Drops = {
    vector3(-538.84,486.74,102.03),
    vector3(-994.16,789.74,171.29),
    vector3(-1948.36,201.31,85.02),
    vector3(51.85,562.23,179.30),
    vector3(-3081.44,222.54,13.02),
    vector3(-815.61,-1329.62,4.0),
    vector3(-1853.12,-361.27,48.27),
    vector3(-1107.21,-1049.33,1.15),
    vector3(-1162.10,-1466.77,3.31),
    vector3(-1808.29,-631.74,10.0),
    vector3(875.63,-507.52,56.48),
    vector3(-1562.30,-288.02,47.28),
    vector3(-588.93,191.32,70.29),
    vector3(237.98,-43.47,68.71),
    vector3(-1320.49,-385.91,35.53),
    vector3(299.57,-1443.33,28.79),
    vector3(-656.64,309.49,81.93),
    vector3(1176.82,-1522.91,33.69),
    vector3(-1528.03,857.90,180.61),
    vector3(-1943.88,461.60,101.09),
    vector3(917.04,-625.91,57.05),
    vector3(-167.77,972.20,235.59),
    vector3(-1568.65,32.22,58.10),
    vector3(298.31,-1976.10,21.34),
    vector3(477.77,-1777.81,27.66),
    vector3(-55.40,-1785.64,26.85),
    vector3(95.69,-279.77,46.30),
    vector3(318.46,-199.77,53.09),
    vector3(1241.97,-578.41,68.43),
    vector3(1373.32,-1522.45,56.08),
    vector3(-1272.13,453.70,94.09),
}

Config.RoadCars = { 'asea', 'blista', 'emperor', 'ingot', 'intruder', 'premier', 'primo', 'regina', 'stanier', 'stratum', 'prairie', 'fugitive' }
Config.LiftCars = { 'sultan', 'tailgater', 'buffalo', 'dominator', 'oracle', 'felon', 'jackal', 'schafter2', 'baller', 'futo', 'penumbra', 'feltzer2',
    'rt3000', 'zr350', 'remus', 'euros', 'futo2', 'warrener2', 'calico' }
Config.Customers = { 'a_m_m_business_01', 'a_f_y_business_01', 'a_m_y_business_02', 'a_f_y_tourist_02', 'a_m_m_eastsa_01', 'a_f_m_bevhills_01',
    'a_m_y_hipster_01', 'a_f_y_hipster_02', 'a_m_m_bevhills_02', 'a_f_m_downtown_01', 'a_m_y_vinewood_01', 'a_f_y_vinewood_04' }
