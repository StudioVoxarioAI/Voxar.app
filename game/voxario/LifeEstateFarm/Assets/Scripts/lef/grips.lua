-- vygenerováno: tools/lef_people_anim.py (neupravovat ručně)
-- úchop nářadí v kosti handslot.r: scale = měřítko modelu nástroje v jednotkách postavy,
-- hold = nesení (nástroj svisle u boku), work = práce (sečení / nabírání); pos a rot jako entity.set_position / set_rotation
return {
    ["Models/people/man_work.glb"] = {
        pitchfork = { scale = 0.8951, hold = { pos = { 0.1177, -0.1766, -0.0264 }, rot = { -61.6700, -56.3200, -105.3500 } }, work = { pos = { -0.0833, 0.6157, 0.4621 }, rot = { -49.2900, -49.9200, -120.7700 } } },
        scythe = { scale = 1.1338, hold = { pos = { -0.0635, -0.2013, 0.3822 }, rot = { 61.6700, 56.3200, 74.6500 } }, work = { pos = { 0.4234, -0.3614, -0.3752 }, rot = { -29.3700, -5.6800, -159.2200 } } },
    },
    ["Models/people/man_casual.glb"] = {
        pitchfork = { scale = 0.8951, hold = { pos = { -0.0219, -0.2021, -0.0272 }, rot = { -95.2400, -67.3300, -104.9500 } }, work = { pos = { 0.3163, 0.5884, 0.3433 }, rot = { -68.1600, -65.5800, -134.3900 } } },
        scythe = { scale = 1.1338, hold = { pos = { -0.0507, -0.1242, 0.4127 }, rot = { 95.2400, 67.3300, 75.0500 } }, work = { pos = { 0.2519, 0.7406, -0.0288 }, rot = { 87.4100, -67.4100, -107.8200 } } },
    },
    ["Models/people/woman_work.glb"] = {
        pitchfork = { scale = 0.8586, hold = { pos = { 0.0301, -0.1176, -0.0550 }, rot = { -102.9600, -48.5300, -95.2600 } }, work = { pos = { 0.2634, 0.4558, 0.4858 }, rot = { -80.9400, -49.2000, -124.2200 } } },
        scythe = { scale = 1.0875, hold = { pos = { 0.0080, -0.1872, 0.3682 }, rot = { 102.9600, 48.5300, 84.7400 } }, work = { pos = { 0.3470, 0.6618, 0.2028 }, rot = { 101.3400, -48.8400, -127.2400 } } },
    },
    ["Models/people/woman_casual.glb"] = {
        pitchfork = { scale = 0.8586, hold = { pos = { 0.0730, -0.1274, -0.0168 }, rot = { -82.3100, -54.0600, -103.6000 } }, work = { pos = { 0.1179, 0.5323, 0.4711 }, rot = { -66.6100, -50.6700, -123.3500 } } },
        scythe = { scale = 1.0875, hold = { pos = { -0.0299, -0.1503, 0.3995 }, rot = { 82.3100, 54.0600, 76.4000 } }, work = { pos = { -0.1109, 0.8307, 0.0739 }, rot = { 77.7000, -53.4700, -78.9500 } } },
    },
}
