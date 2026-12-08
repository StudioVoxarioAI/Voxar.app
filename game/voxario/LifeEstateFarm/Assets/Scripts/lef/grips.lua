-- vygenerováno: tools/lef_people_anim.py (neupravovat ručně)
-- úchop nářadí v kosti handslot.r: scale = měřítko modelu nástroje v jednotkách postavy,
-- hold = nesení (nástroj svisle u boku), work = práce (sečení / nabírání); pos a rot jako entity.set_position / set_rotation
return {
    ["Models/people/man_work.glb"] = {
        pitchfork = { scale = 0.8951, hold = { pos = { 0.1915, -0.1785, -0.0723 }, rot = { -46.5000, -59.6600, -104.8400 } }, work = { pos = { 0.4906, 0.4971, 0.2169 }, rot = { -89.5500, -72.5500, -127.7300 } } },
        scythe = { scale = 1.1338, hold = { pos = { -0.0273, -0.1997, 0.2902 }, rot = { 46.5000, 59.6600, 75.1600 } }, work = { pos = { 0.6397, 0.0410, 0.4624 }, rot = { 48.0100, -7.7100, -130.8100 } } },
    },
    ["Models/people/man_casual.glb"] = {
        pitchfork = { scale = 0.8951, hold = { pos = { 0.1914, -0.1785, -0.0729 }, rot = { -46.5500, -59.4200, -104.8500 } }, work = { pos = { 0.4883, 0.4996, 0.2117 }, rot = { -88.6200, -73.0100, -128.6000 } } },
        scythe = { scale = 1.1338, hold = { pos = { -0.0276, -0.2009, 0.2893 }, rot = { 46.5500, 59.4200, 75.1500 } }, work = { pos = { 0.6415, 0.0548, 0.4588 }, rot = { 48.1800, -8.3400, -129.9900 } } },
    },
    ["Models/people/woman_work.glb"] = {
        pitchfork = { scale = 0.8586, hold = { pos = { 0.1359, -0.1414, -0.0536 }, rot = { -48.4400, -57.6200, -110.6300 } }, work = { pos = { 0.4635, 0.4730, 0.1908 }, rot = { -82.4900, -74.4300, -135.9400 } } },
        scythe = { scale = 1.0875, hold = { pos = { -0.0737, -0.1482, 0.2948 }, rot = { 48.4400, 57.6200, 69.3700 } }, work = { pos = { 0.6310, -0.0159, 0.4179 }, rot = { 44.3500, -7.1900, -133.5400 } } },
    },
    ["Models/people/woman_casual.glb"] = {
        pitchfork = { scale = 0.8586, hold = { pos = { 0.1358, -0.1414, -0.0540 }, rot = { -48.5200, -57.4000, -110.6200 } }, work = { pos = { 0.4507, 0.4974, 0.1746 }, rot = { -92.1000, -75.3600, -123.7500 } } },
        scythe = { scale = 1.0875, hold = { pos = { -0.0740, -0.1493, 0.2942 }, rot = { 48.5200, 57.4000, 69.3800 } }, work = { pos = { 0.6338, 0.0069, 0.4149 }, rot = { 44.6700, -7.9500, -131.9700 } } },
    },
}
