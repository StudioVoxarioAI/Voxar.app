-- vygenerováno: tools/lef_people_anim.py (neupravovat ručně)
-- úchop nářadí v kosti handslot.r: scale = měřítko modelu nástroje v jednotkách postavy,
-- hold = nesení (nástroj svisle u boku), work = práce (sečení / nabírání); pos a rot jako entity.set_position / set_rotation
return {
    ["Models/people/man_work.glb"] = {
        pitchfork = { scale = 0.8951, hold = { pos = { 0.1296, -0.1528, -0.0639 }, rot = { -64.9800, -57.4100, -101.4100 } }, work = { pos = { -0.0730, 0.6340, 0.4253 }, rot = { -52.3400, -51.9300, -116.8500 } } },
        scythe = { scale = 1.1338, hold = { pos = { -0.2211, -0.3894, -0.2565 }, rot = { 30.0800, -13.1700, 10.0600 } }, work = { pos = { -0.1202, 0.4428, 0.2802 }, rot = { 35.7900, 29.2100, -72.4200 } } },
        barrow = { side = 0.1450, fwd = 0.0769, up = 0.4363 },   -- úchop kolečka (zlomky výšky postavy, souřadnice hry)
    },
    ["Models/people/man_casual.glb"] = {
        pitchfork = { scale = 0.8951, hold = { pos = { -0.0265, -0.2074, -0.0509 }, rot = { -92.5200, -67.4100, -107.9000 } }, work = { pos = { 0.3206, 0.5841, 0.3156 }, rot = { -72.0100, -66.2000, -130.1700 } } },
        scythe = { scale = 1.1338, hold = { pos = { -0.4855, -0.2335, -0.1200 }, rot = { 22.5700, 0.9700, -20.2300 } }, work = { pos = { 0.1600, 0.4418, 0.2338 }, rot = { 25.0800, 22.5700, -110.6300 } } },
        barrow = { side = 0.1450, fwd = 0.0769, up = 0.4573 },   -- úchop kolečka (zlomky výšky postavy, souřadnice hry)
    },
    ["Models/people/woman_work.glb"] = {
        pitchfork = { scale = 0.8586, hold = { pos = { 0.0373, -0.1087, -0.0799 }, rot = { -103.8000, -48.3500, -94.1400 } }, work = { pos = { 0.2715, 0.4684, 0.4578 }, rot = { -83.8600, -49.5300, -120.3800 } } },
        scythe = { scale = 1.0875, hold = { pos = { -0.4033, -0.1433, -0.1389 }, rot = { 40.8100, 9.1200, -14.5400 } }, work = { pos = { 0.1613, 0.3631, 0.3401 }, rot = { 27.0100, 40.1900, -112.3300 } } },
        barrow = { side = 0.1554, fwd = 0.1028, up = 0.4480 },   -- úchop kolečka (zlomky výšky postavy, souřadnice hry)
    },
    ["Models/people/woman_casual.glb"] = {
        pitchfork = { scale = 0.8586, hold = { pos = { 0.0687, -0.1036, -0.0433 }, rot = { -85.3800, -53.2100, -98.3400 } }, work = { pos = { 0.1030, 0.5427, 0.4748 }, rot = { -67.8400, -49.8700, -120.6200 } } },
        scythe = { scale = 1.0875, hold = { pos = { -0.3396, -0.2236, -0.1764 }, rot = { 36.7000, -2.7700, -4.6400 } }, work = { pos = { 0.0291, 0.4160, 0.3344 }, rot = { 35.4500, 36.6500, -92.5800 } } },
        barrow = { side = 0.1554, fwd = 0.1028, up = 0.4528 },   -- úchop kolečka (zlomky výšky postavy, souřadnice hry)
    },
}
