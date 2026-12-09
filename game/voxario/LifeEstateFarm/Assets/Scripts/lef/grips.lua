-- vygenerováno: tools/lef_people_anim.py (neupravovat ručně)
-- úchop nářadí v kosti handslot.r: scale = měřítko modelu nástroje v jednotkách postavy,
-- hold = nesení (nástroj svisle u boku), work = práce (sečení / nabírání); pos a rot jako entity.set_position / set_rotation
return {
    ["Models/people/man_work.glb"] = {
        pitchfork = { scale = 0.8951, hold = { pos = { 0.1681, -0.1335, -0.0759 }, rot = { -68.5100, -58.3600, -97.2300 } }, work = { pos = { -0.0584, 0.6356, 0.4015 }, rot = { -54.0000, -52.8900, -114.7500 } } },
        scythe = { scale = 1.1338, hold = { pos = { -0.1841, -0.3795, -0.2535 }, rot = { 29.8200, -11.0800, 11.3000 } }, work = { pos = { -0.0945, 0.4663, 0.2503 }, rot = { 37.6000, 29.2100, -72.4200 } } },
    },
    ["Models/people/man_casual.glb"] = {
        pitchfork = { scale = 0.8951, hold = { pos = { -0.0415, -0.2131, -0.0252 }, rot = { -86.8800, -67.4000, -114.0100 } }, work = { pos = { 0.3183, 0.5603, 0.3433 }, rot = { -67.0800, -65.3800, -135.5800 } } },
        scythe = { scale = 1.1338, hold = { pos = { -0.4981, -0.2331, -0.1102 }, rot = { 22.5700, -1.2000, -21.1300 } }, work = { pos = { 0.1552, 0.4363, 0.2591 }, rot = { 27.2500, 22.5700, -110.6300 } } },
    },
    ["Models/people/woman_work.glb"] = {
        pitchfork = { scale = 0.8586, hold = { pos = { 0.0217, -0.0942, -0.0888 }, rot = { -105.8300, -47.8700, -91.4100 } }, work = { pos = { 0.2708, 0.4702, 0.4604 }, rot = { -83.8100, -49.5300, -120.4400 } } },
        scythe = { scale = 1.0875, hold = { pos = { -0.4193, -0.1376, -0.1379 }, rot = { 41.0300, 10.5400, -13.2900 } }, work = { pos = { 0.1519, 0.3692, 0.3395 }, rot = { 23.3500, 40.1900, -112.3300 } } },
    },
    ["Models/people/woman_casual.glb"] = {
        pitchfork = { scale = 0.8586, hold = { pos = { 0.0416, -0.1098, -0.0334 }, rot = { -83.9900, -53.1100, -100.0800 } }, work = { pos = { 0.0975, 0.5391, 0.4894 }, rot = { -66.5900, -49.4200, -122.2600 } } },
        scythe = { scale = 1.0875, hold = { pos = { -0.3660, -0.2254, -0.1723 }, rot = { 36.7400, -3.6000, -5.2600 } }, work = { pos = { 0.0130, 0.4088, 0.3511 }, rot = { 33.1100, 36.6500, -92.5800 } } },
    },
}
