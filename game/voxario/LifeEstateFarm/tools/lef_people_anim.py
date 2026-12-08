#!/usr/bin/env python3
"""Life Estate Farm – úprava postav (Models/people/*.glb) v kódu.

1) Váhy kůže: vrcholy trupu a boků, které automatický rig přivázal k paži nebo ruce,
   se přesunou na páteř/pánev a přechod v podpaží se vyhladí (jinak se při spuštěné
   paži trup trhá a je v boku vidět „díra“).
2) Vlastní animace počítané z kostry (bez převzatých rytířských klipů):
   Farm_Idle, Farm_Walk, Farm_Carry, Farm_Run, Farm_Hold (stání s nářadím),
   Farm_HoldWalk (chůze s nářadím), Farm_Mow (sečení kosou), Farm_Fork (nabírání vidlemi).
   Nářadí drží pravá ruka (kost handslot.r) s pevným úchopem GRIP, levá ruka u kosy
   a vidlí dosahuje na druhou rukojeť (IK dvou kostí).

Spuštění:  python3 tools/lef_people_anim.py [--preview DIR] [modely…]
Úprava je idempotentní: původní váhy se uloží do asset.extras a animace Farm_* se
při dalším běhu nahradí (stará data v bufferu se odstraní kompaktací).
"""
import io, json, math, os, struct, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
PEOPLE = os.path.join(HERE, '..', 'Assets', 'Models', 'people')
TOOLS = os.path.join(HERE, '..', 'Assets', 'Models', 'tools')
MODELS = ['man_work', 'man_casual', 'woman_work', 'woman_casual']
FIX_VERSION = 1

# úchop nářadí v pravé ruce: natočení nástroje vůči kosti handslot.r (stupně, pořadí jako engine: Rz*Ry*Rx)
# a bod úchopu na nástroji (souřadnice modelu nástroje). Stejné hodnoty používá main.lua (G.GRIP).
GRIP_POINT = {'scythe': np.array([0.0, 0.10, 0.0]), 'pitchfork': np.array([0.0, -0.35, 0.0])}
TOOL_LEN = {'scythe': 1.70, 'pitchfork': 1.45}      # délka nástroje ve světě (m)
TOOL_RAW = 1.903                                      # výška modelů nástrojů v jejich jednotkách

# ------------------------------------------------------------------ GLB
CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}


class GLB:
    def __init__(self, path):
        b = open(path, 'rb').read()
        l = struct.unpack('<I', b[12:16])[0]
        self.j = json.loads(b[20:20 + l])
        bl = struct.unpack('<I', b[20 + l:24 + l])[0]
        self.bin = bytearray(b[28 + l:28 + l + bl])

    def acc(self, i):
        a = self.j['accessors'][i]; bv = self.j['bufferViews'][a['bufferView']]
        n = NC[a['type']]; dt = CT[a['componentType']]
        off = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
        st = bv.get('byteStride', 0); isz = np.dtype(dt).itemsize * n
        if st and st != isz:
            raw = np.frombuffer(bytes(self.bin), np.uint8, a['count'] * st, off).reshape(a['count'], st)[:, :isz]
            return np.ascontiguousarray(raw).view(dt).reshape(a['count'], n)
        return np.frombuffer(bytes(self.bin[off:off + a['count'] * isz]), dt).reshape(a['count'], n).copy()

    def write_acc(self, i, data):
        a = self.j['accessors'][i]; bv = self.j['bufferViews'][a['bufferView']]
        dt = CT[a['componentType']]
        raw = np.ascontiguousarray(data.astype(dt)).tobytes()
        off = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
        assert not bv.get('byteStride') or bv['byteStride'] == len(raw) // a['count']
        self.bin[off:off + len(raw)] = raw

    def add_data(self, arr, ctype, atype, minmax=False):
        arr = np.ascontiguousarray(arr.astype(CT[ctype]))
        while len(self.bin) % 4: self.bin.append(0)
        off = len(self.bin); raw = arr.tobytes(); self.bin += raw
        self.j['bufferViews'].append({'buffer': 0, 'byteOffset': off, 'byteLength': len(raw)})
        a = {'bufferView': len(self.j['bufferViews']) - 1, 'componentType': ctype, 'count': int(arr.shape[0]), 'type': atype}
        if minmax:
            a['min'] = [float(x) for x in np.atleast_1d(arr.min(0))]; a['max'] = [float(x) for x in np.atleast_1d(arr.max(0))]
        self.j['accessors'].append(a)
        return len(self.j['accessors']) - 1

    def compact(self):
        """odstraní nepoužité accessory a bufferViews (po nahrazení animací) a přeskládá buffer"""
        j = self.j; used_acc = set()

        def walk(o):
            if isinstance(o, dict):
                for k, v in o.items():
                    if k in ('indices', 'input', 'output', 'inverseBindMatrices') and isinstance(v, int): used_acc.add(v)
                    elif k == 'attributes': used_acc.update(v.values())
                    else: walk(v)
            elif isinstance(o, list):
                for v in o: walk(v)
        walk(j.get('meshes', [])); walk(j.get('skins', [])); walk(j.get('animations', []))
        acc_map = {}; new_acc = []
        for i, a in enumerate(j['accessors']):
            if i in used_acc: acc_map[i] = len(new_acc); new_acc.append(a)
        used_bv = {a['bufferView'] for a in new_acc if 'bufferView' in a}
        for im in j.get('images', []):
            if 'bufferView' in im: used_bv.add(im['bufferView'])
        bv_map = {}; new_bv = []; new_bin = bytearray()
        for i, bv in enumerate(j['bufferViews']):
            if i not in used_bv: continue
            while len(new_bin) % 4: new_bin.append(0)
            o = bv.get('byteOffset', 0); data = self.bin[o:o + bv['byteLength']]
            nb = dict(bv); nb['byteOffset'] = len(new_bin); new_bin += data
            bv_map[i] = len(new_bv); new_bv.append(nb)
        for a in new_acc:
            if 'bufferView' in a: a['bufferView'] = bv_map[a['bufferView']]
        for im in j.get('images', []):
            if 'bufferView' in im: im['bufferView'] = bv_map[im['bufferView']]

        def remap(o):
            if isinstance(o, dict):
                for k, v in list(o.items()):
                    if k in ('indices', 'input', 'output', 'inverseBindMatrices') and isinstance(v, int): o[k] = acc_map[v]
                    elif k == 'attributes': o[k] = {kk: acc_map[vv] for kk, vv in v.items()}
                    else: remap(v)
            elif isinstance(o, list):
                for v in o: remap(v)
        remap(j.get('meshes', [])); remap(j.get('skins', [])); remap(j.get('animations', []))
        j['accessors'] = new_acc; j['bufferViews'] = new_bv; self.bin = new_bin

    def save(self, path):
        while len(self.bin) % 4: self.bin.append(0)
        self.j['buffers'] = [{'byteLength': len(self.bin)}]
        js = json.dumps(self.j, separators=(',', ':')).encode()
        while len(js) % 4: js += b' '
        total = 12 + 8 + len(js) + 8 + len(self.bin)
        with open(path + '.tmp', 'wb') as f:
            f.write(struct.pack('<III', 0x46546C67, 2, total))
            f.write(struct.pack('<II', len(js), 0x4E4F534A)); f.write(js)
            f.write(struct.pack('<II', len(self.bin), 0x004E4942)); f.write(self.bin)
        os.replace(path + '.tmp', path)


# ------------------------------------------------------------------ kvaterniony (x, y, z, w)
def qmul(a, b):
    x1, y1, z1, w1 = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    x2, y2, z2, w2 = b[..., 0], b[..., 1], b[..., 2], b[..., 3]
    return np.stack([w1 * x2 + x1 * w2 + y1 * z2 - z1 * y2, w1 * y2 - x1 * z2 + y1 * w2 + z1 * x2,
                     w1 * z2 + x1 * y2 - y1 * x2 + z1 * w2, w1 * w2 - x1 * x2 - y1 * y2 - z1 * z2], -1)


def qinv(q): return q * np.array([-1, -1, -1, 1.0])


def qrot(q, v):
    u = q[..., :3]; w = q[..., 3:4]; t = 2 * np.cross(u, v); return v + w * t + np.cross(u, t)


def qaxis(ax, deg):
    ax = np.asarray(ax, float); n = np.linalg.norm(ax)
    if n < 1e-9 or abs(deg) < 1e-9: return np.array([0, 0, 0, 1.0])
    h = math.radians(deg) / 2
    return np.concatenate([ax / n * math.sin(h), [math.cos(h)]])


def qbetween(a, b):
    a = a / np.linalg.norm(a); b = b / np.linalg.norm(b); c = np.cross(a, b); d = float(a @ b)
    if d < -0.99999:
        ax = np.cross(a, [1, 0, 0]) if abs(a[0]) < 0.9 else np.cross(a, [0, 1, 0])
        return qaxis(ax, 180)
    q = np.concatenate([c, [1 + d]]); return q / np.linalg.norm(q)


def qmat(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def mat2q(m):
    t = np.trace(m)
    if t > 0:
        s = math.sqrt(t + 1) * 2; return np.array([(m[2, 1] - m[1, 2]) / s, (m[0, 2] - m[2, 0]) / s, (m[1, 0] - m[0, 1]) / s, 0.25 * s])
    i = int(np.argmax(np.diag(m)))
    if i == 0:
        s = math.sqrt(1 + m[0, 0] - m[1, 1] - m[2, 2]) * 2
        return np.array([0.25 * s, (m[0, 1] + m[1, 0]) / s, (m[0, 2] + m[2, 0]) / s, (m[2, 1] - m[1, 2]) / s])
    if i == 1:
        s = math.sqrt(1 + m[1, 1] - m[0, 0] - m[2, 2]) * 2
        return np.array([(m[0, 1] + m[1, 0]) / s, 0.25 * s, (m[1, 2] + m[2, 1]) / s, (m[0, 2] - m[2, 0]) / s])
    s = math.sqrt(1 + m[2, 2] - m[0, 0] - m[1, 1]) * 2
    return np.array([(m[0, 2] + m[2, 0]) / s, (m[1, 2] + m[2, 1]) / s, 0.25 * s, (m[1, 0] - m[0, 1]) / s])


def euler_zyx(q):
    """stupně (x, y, z) pro engine: R = Rz(z) * Ry(y) * Rx(x)"""
    m = qmat(q)
    y = math.degrees(math.asin(max(-1, min(1, -m[2, 0]))))
    x = math.degrees(math.atan2(m[2, 1], m[2, 2])); z = math.degrees(math.atan2(m[1, 0], m[0, 0]))
    return x, y, z


def zyx_q(x, y, z): return qmul(qmul(qaxis([0, 0, 1], z), qaxis([0, 1, 0], y)), qaxis([1, 0, 0], x))


# ------------------------------------------------------------------ kostra
class Rig:
    def __init__(self, g):
        self.g = g; j = g.j; N = len(j['nodes'])
        self.par = {}
        for i, n in enumerate(j['nodes']):
            for c in n.get('children', []): self.par[c] = i
        self.T = np.array([n.get('translation', [0, 0, 0]) for n in j['nodes']], float)
        self.R = np.array([n.get('rotation', [0, 0, 0, 1]) for n in j['nodes']], float)
        self.S = np.array([n.get('scale', [1, 1, 1]) for n in j['nodes']], float)
        self.names = {n.get('name'): i for i, n in enumerate(j['nodes'])}
        self.joints = j['skins'][0]['joints']
        self.order = []; seen = set()

        def visit(i):
            if i in seen: return
            p = self.par.get(i)
            if p is not None: visit(p)
            seen.add(i); self.order.append(i)
        for i in range(N): visit(i)
        self.WP, self.WR = self.fk(self.T, self.R)
        self.n = lambda s: self.names[s]

    def fk(self, T, R):
        N = len(T); WP = np.zeros((N, 3)); WR = np.zeros((N, 4))
        for i in self.order:
            p = self.par.get(i)
            if p is None: WP[i] = T[i]; WR[i] = R[i]
            else: WP[i] = WP[p] + qrot(WR[p], T[i] * self.Sw(p)); WR[i] = qmul(WR[p], R[i])
        return WP, WR

    def Sw(self, i):
        s = np.ones(3)
        while i is not None: s = s * self.S[i]; i = self.par.get(i)
        return s

    def pose(self, own, override=None, pelvis=np.zeros(3)):
        """own: {jméno: kvaternion ve světovém klidovém rámci}, override: {jméno: celkové D}
        vrací lokální rotace, D a světové polohy kloubů"""
        override = override or {}
        N = len(self.T); D = np.tile([0, 0, 0, 1.0], (N, 1)); P = self.WP.copy()
        pel = self.n('pelvis')
        for i in self.order:
            p = self.par.get(i); nm = self.g.j['nodes'][i].get('name')
            Dp = D[p] if p is not None else np.array([0, 0, 0, 1.0])
            if nm in override: D[i] = override[nm]
            else: D[i] = qmul(Dp, own[nm]) if nm in own else Dp
            if p is not None: P[i] = P[p] + qrot(Dp, self.WP[i] - self.WP[p])
            if i == pel: P[i] = P[i] + pelvis
        R = self.R.copy(); T = self.T.copy()
        for i in self.order:
            p = self.par.get(i)
            Wn = qmul(D[i], self.WR[i])
            if p is None: R[i] = Wn
            else:
                Wpn = qmul(D[p], self.WR[p]); r = qmul(qinv(Wpn), Wn); R[i] = r / np.linalg.norm(r)
        # posun pánve: přepočet do rámce rodiče
        pp = self.par.get(pel)
        Wp = self.WR[pp] if pp is not None else np.array([0, 0, 0, 1.0])
        T[pel] = self.T[pel] + qrot(qinv(Wp), pelvis) / self.Sw(pp) if pp is not None else self.T[pel] + pelvis
        return R, T, D, P


# ------------------------------------------------------------------ váhy
def segdist(P, a, b):
    ab = b - a; t = np.clip(((P - a) @ ab) / (ab @ ab), 0, 1)
    return np.linalg.norm(P - (a + t[:, None] * ab), axis=1)


def fix_weights(rig, P, I, J, W):
    import scipy.sparse as sp
    jn = {rig.g.j['nodes'][jj]['name']: k for k, jj in enumerate(rig.joints)}
    WP = rig.WP; n = rig.n
    nj = len(rig.joints)
    D = np.zeros((len(P), nj)); np.add.at(D, (np.repeat(np.arange(len(P)), 4), J.ravel()), W.ravel())
    y = P[:, 1]
    tgt = np.where(y > WP[n('spine_03')][1] + 0.05, jn['spine_03'],
          np.where(y > WP[n('spine_02')][1], jn['spine_02'],
          np.where(y > WP[n('spine_01')][1], jn['spine_01'], jn['pelvis'])))
    for side in 'lr':
        ua, la, ha = WP[n('upperarm_' + side)], WP[n('lowerarm_' + side)], WP[n('hand_' + side)]
        tip = WP[n('middle_03_' + side)]; tip = tip + (tip - ha) * 0.35
        sgn = 1 if side == 'l' else -1
        wrong = (P[:, 0] * sgn) < 0.02
        groups = [([k for nm, k in jn.items() if nm in ('upperarm_' + side, 'lowerarm_' + side)], np.minimum(segdist(P, ua, la), segdist(P, la, ha))),
                  ([k for nm, k in jn.items() if nm.endswith('_' + side) and nm.split('_')[0] in ('hand', 'index', 'middle', 'ring', 'pinky', 'thumb')], segdist(P, ha, tip))]
        for ks, dd in groups:
            gw = D[:, ks].sum(1)
            R = np.percentile(dd[gw > 0.9], 97)
            f = np.clip((dd - R * 1.05) / (R * 0.3), 0, 1); f = np.where(wrong, 1.0, f)
            moved = D[:, ks] * f[:, None]
            D[:, ks] -= moved
            D[np.arange(len(P)), tgt] += moved.sum(1)
    # vyhlazení přechodu paže/trup na svařené síti
    k = np.round(P * 1e4).astype(np.int64); _, inv = np.unique(k, axis=0, return_inverse=True); inv = inv.ravel()
    nw = inv.max() + 1; T = inv[I]
    r = np.concatenate([T[:, 0], T[:, 1], T[:, 2], T[:, 1], T[:, 2], T[:, 0]]); c = np.concatenate([T[:, 1], T[:, 2], T[:, 0], T[:, 0], T[:, 1], T[:, 2]])
    A = sp.csr_matrix((np.ones(len(r)), (r, c)), shape=(nw, nw)); A.data[:] = 1
    deg = np.asarray(A.sum(1)).ravel(); S = sp.diags(1 / np.maximum(deg, 1)) @ A
    cnt = np.bincount(inv, minlength=nw)
    Dw = np.zeros((nw, nj)); np.add.at(Dw, inv, D); Dw /= cnt[:, None]
    Pw = np.zeros((nw, 3)); np.add.at(Pw, inv, P); Pw /= cnt[:, None]
    arm = [k for nm, k in jn.items() if nm.split('_')[0] in ('upperarm', 'lowerarm', 'hand', 'index', 'middle', 'ring', 'pinky', 'thumb', 'clavicle')]
    hk = [k for nm, k in jn.items() if nm.split('_')[0] in ('hand', 'index', 'middle', 'ring', 'pinky', 'thumb')]
    aw = Dw[:, arm].sum(1)
    mask = np.abs(S @ aw - aw) > 0.08
    for _ in range(4): mask = mask | ((A @ mask.astype(float)) > 0)
    mask &= (Pw[:, 1] > WP[n('pelvis')][1] - 0.15) & (Pw[:, 1] < WP[n('neck_01')][1]) & (Dw[:, hk].sum(1) < 0.5)
    for _ in range(12):
        Dn = S @ Dw; Dw[mask] = 0.5 * Dw[mask] + 0.5 * Dn[mask]
    D = Dw[inv]
    top = np.argsort(-D, 1)[:, :4]
    Wn = np.take_along_axis(D, top, 1); Wn /= Wn.sum(1, keepdims=True)
    return top, Wn, int(mask.sum())


# ------------------------------------------------------------------ pohyby
X, Y, Z = np.array([1.0, 0, 0]), np.array([0, 1.0, 0]), np.array([0, 0, 1.0])
FINGERS = ('index', 'middle', 'ring', 'pinky')


def bump(ph, c, w):
    d = (ph - c + 0.5) % 1.0 - 0.5
    return math.exp(-0.5 * (d / w) ** 2)


class Poser:
    """skládá pózy v klidovém rámci postavy (Y nahoru, Z dopředu, X = levá strana postavy)"""

    def __init__(self, rig):
        self.rig = rig; n = rig.n; WP = rig.WP
        self.leg = WP[n('thigh_l')][1] - WP[n('foot_l')][1]
        self.ua = {s: WP[n('upperarm_' + s)] for s in 'lr'}
        # úhel paže od svislice v klidu (A-póza)
        self.arm_abd = {}
        for s in 'lr':
            d = WP[n('lowerarm_' + s)] - WP[n('upperarm_' + s)]
            self.arm_abd[s] = math.degrees(math.atan2(abs(d[0]), -d[1]))
        # osa ohybu prstů (přes klouby) – kladný úhel = do dlaně
        self.curl_axis = {}
        for s in 'lr':
            a = WP[n('index_01_' + s)] - WP[n('pinky_01_' + s)]
            a = a / np.linalg.norm(a)
            palm = np.array([1.0 if s == 'r' else -1.0, 0, 0.2])
            tip = WP[n('middle_03_' + s)] - WP[n('middle_01_' + s)]
            moved = qrot(qaxis(a, 30), tip)
            if (moved - tip) @ palm < 0: a = -a
            self.curl_axis[s] = a
        # body pro kontakt se zemí: pata a špička
        self.heel = {s: np.array([WP[n('foot_' + s)][0], 0.0, WP[n('foot_' + s)][2] - 0.04]) for s in 'lr'}
        self.toe = {s: WP[n('ball_' + s)] + np.array([0, -0.015, 0.07]) for s in 'lr'}
        self.ground0 = min(min(self.heel[s][1], self.toe[s][1]) for s in 'lr')

    def arms_down(self, own, s, extra_abd=0.0, flex=0.0, elbow=10.0, twist=0.0):
        """paže dolů k tělu: odklon od těla extra_abd, předpažení flex, ohnutí lokte elbow (stupně)"""
        sgn = 1 if s == 'l' else -1
        target = 8.0 + extra_abd
        q = qaxis(Z, -sgn * (self.arm_abd[s] - target))
        q = qmul(qaxis(X, -flex), q)
        if twist: q = qmul(q, qaxis(self.rig.WP[self.rig.n('lowerarm_' + s)] - self.rig.WP[self.rig.n('upperarm_' + s)], twist))
        own['upperarm_' + s] = q
        d = self.rig.WP[self.rig.n('lowerarm_' + s)] - self.rig.WP[self.rig.n('upperarm_' + s)]
        own['lowerarm_' + s] = qaxis(np.cross(d, Z), elbow)

    def curl(self, own, s, amount=1.0, thumb=1.0):
        a = self.curl_axis[s]
        for f in FINGERS:
            for k, ang in ((1, 55), (2, 70), (3, 45)):
                own['%s_0%d_%s' % (f, k, s)] = qaxis(a, ang * amount)
        hand = self.rig.WP[self.rig.n('hand_' + s)]; mid = self.rig.WP[self.rig.n('middle_01_' + s)]
        own['thumb_01_' + s] = qaxis(mid - hand, (25 if s == 'r' else -25) * thumb)
        own['thumb_02_' + s] = qaxis(a, 25 * thumb)
        own['thumb_03_' + s] = qaxis(a, 30 * thumb)

    def relax(self, own, s):
        a = self.curl_axis[s]
        for f in FINGERS:
            for k, ang in ((1, 12), (2, 16), (3, 10)):
                own['%s_0%d_%s' % (f, k, s)] = qaxis(a, ang)

    def legs(self, own, s, hip, knee, ankle, abd=0.0):
        sgn = 1 if s == 'l' else -1
        own['thigh_' + s] = qmul(qaxis(Z, sgn * abd), qaxis(X, -hip))
        own['calf_' + s] = qaxis(X, knee)
        own['foot_' + s] = qaxis(X, -ankle)

    def ground(self, D, P):
        """posun pánve dolů/nahoru tak, aby nejnižší bod chodidla byl na zemi"""
        rig = self.rig; n = rig.n; low = 1e9
        for s in 'lr':
            f = n('foot_' + s); b = n('ball_' + s)
            heel = P[f] + qrot(D[f], self.heel[s] - rig.WP[f])
            toe = P[b] + qrot(D[b], self.toe[s] - rig.WP[b])
            low = min(low, heel[1], toe[1])
        return self.ground0 - low


def ik2(root, target, l1, l2, pole):
    """dvě kosti: vrací polohu lokte"""
    d = target - root; dist = np.linalg.norm(d)
    dist = min(dist, (l1 + l2) * 0.999); dist = max(dist, abs(l1 - l2) * 1.001)
    dn = d / np.linalg.norm(d)
    a = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist); h = math.sqrt(max(0.0, l1 * l1 - a * a))
    pv = pole - root; pv = pv - dn * (pv @ dn); pv = pv / (np.linalg.norm(pv) + 1e-9)
    return root + dn * a + pv * h


class Clips:
    def __init__(self, rig, grips):
        self.rig = rig; self.ps = Poser(rig); self.grips = grips
        n = rig.n; WP = rig.WP
        self.l_ua = {s: np.linalg.norm(WP[n('lowerarm_' + s)] - WP[n('upperarm_' + s)]) for s in 'lr'}
        self.l_la = {s: np.linalg.norm(WP[n('hand_' + s)] - WP[n('lowerarm_' + s)]) for s in 'lr'}
        hs = n('handslot.r'); h = n('hand_r')
        self.slot_off = rig.WP[hs] - rig.WP[h]          # klidový posun handslot vůči ruce (svět)
        self.slot_rot = qmul(qinv(rig.WR[h]), rig.WR[hs])
        self.height = max(WP[n('head')][1] + 0.2, 1.0)

    # ---------------- základní postoj
    def base(self, own, t=0.0, breath=True):
        ps = self.ps
        for s in 'lr':
            ps.arms_down(own, s, extra_abd=2.0, flex=4.0, elbow=12.0)
            ps.relax(own, s)
        if breath:
            b = math.sin(2 * math.pi * t / 4.0)
            own['spine_03'] = qaxis(X, 1.2 * b)
            own['neck_01'] = qaxis(X, -0.8 * b)
        return own

    def finish(self, own, override=None, pelvis=None, ground=True, lift=0.0):
        rig = self.rig
        R, T, D, P = rig.pose(own, override, np.zeros(3) if pelvis is None else pelvis)
        if ground:
            dy = self.ps.ground(D, P)
            pel = np.array([0, dy + lift, 0]) + (np.zeros(3) if pelvis is None else pelvis)
            R, T, D, P = rig.pose(own, override, pel)
        return R, T, D, P

    # ---------------- klid
    def idle(self, t):
        own = self.base({}, t)
        sway = math.sin(2 * math.pi * t / 8.0)
        own['pelvis'] = qaxis(Z, 1.2 * sway)
        own['spine_01'] = qaxis(Z, -0.8 * sway)
        own['head'] = qaxis(Y, 4.0 * math.sin(2 * math.pi * t / 8.0 + 1.0))
        ps = self.ps
        ps.legs(own, 'l', 2 + 1.5 * sway, 4 + 2 * max(0, sway), -2 - 1.5 * sway, abd=1.5)
        ps.legs(own, 'r', 2 - 1.5 * sway, 4 + 2 * max(0, -sway), -2 + 1.5 * sway, abd=1.5)
        return self.finish(own, pelvis=np.array([0.01 * sway, 0, 0]))

    # ---------------- chůze / běh
    def gait(self, ph, run=False, carry=False, hold=False):
        ps = self.ps; own = {}
        for s, off in (('l', 0.0), ('r', 0.5)):
            p = (ph + off) % 1.0
            if run:
                hip = 12 + 33 * math.cos(2 * math.pi * p)
                knee = 22 * bump(p, 0.12, 0.07) + 105 * bump(p, 0.68, 0.13) + 12
                ankle = -8 * bump(p, 0.05, 0.04) + 14 * bump(p, 0.3, 0.08) - 22 * bump(p, 0.48, 0.06)
            else:
                hip = 5 + 19 * math.cos(2 * math.pi * p)
                knee = 14 * bump(p, 0.13, 0.07) + 58 * bump(p, 0.72, 0.11) + 4
                ankle = -6 * bump(p, 0.07, 0.04) + 9 * bump(p, 0.42, 0.1) - 16 * bump(p, 0.6, 0.05) + 4 * bump(p, 0.85, 0.08)
            ps.legs(own, s, hip, knee, ankle, abd=1.0)
        c = math.cos(2 * math.pi * ph)
        yaw = (7 if run else 5) * c
        own['pelvis'] = qmul(qaxis(Y, yaw), qaxis(Z, (2.5 if not run else 1.5) * math.cos(4 * math.pi * ph)))
        lean = 9 if run else 3
        own['spine_01'] = qmul(qaxis(X, lean * 0.5), qaxis(Y, -yaw * 0.6))
        own['spine_02'] = qaxis(Y, -yaw * 0.5)
        own['spine_03'] = qaxis(X, lean * 0.5)
        own['neck_01'] = qmul(qaxis(Y, -yaw * 0.3), qaxis(X, -lean * 0.7))
        # paže proti nohám
        sw = (38 if run else 18) * c
        for s, sg in (('l', -1), ('r', 1)):
            if carry:
                ps.arms_down(own, s, extra_abd=6, flex=38, elbow=78)
                ps.curl(own, s, 0.6, 0.5)
            elif hold and s == 'r':
                continue
            else:
                f = sg * sw
                ps.arms_down(own, s, extra_abd=3 if not run else 8, flex=f + (6 if run else 2),
                             elbow=(70 if run else 14) + max(0, f) * (0.6 if run else 0.5))
                if run: ps.curl(own, s, 0.5, 0.4)
                else: ps.relax(own, s)
        bob = 0.0
        if run:
            bob = 0.05 * max(0.0, math.sin(4 * math.pi * (ph - 0.12)))
        return own, bob

    def walk(self, t, period, **kw):
        own, _ = self.gait(t / period % 1.0, **kw)
        return self.finish(own)

    def run(self, t, period):
        own, bob = self.gait(t / period % 1.0, run=True)
        return self.finish(own, lift=bob)

    # ---------------- nářadí
    # grips[tool] = {'k': měřítko, 'hold': {'q','p'}, 'work': {'q','p'}}; bod úchopu nástroje leží v handslot.r
    def slot_for(self, grip_world, Rt, tool, mode):
        g = self.grips[tool]; gm = g[mode]
        Rs = qmul(Rt, qinv(gm['q']))
        O = grip_world - qrot(Rt, TOOLCFG[tool][mode + '_grip'] * g['k'])
        return O - qrot(Rs, gm['p']), Rs

    def hand_for_tool(self, Rt, tool, mode):
        rig = self.rig; h = rig.n('hand_r')
        Rs = qmul(Rt, qinv(self.grips[tool][mode]['q']))
        Rh = qmul(Rs, qinv(self.slot_rot))
        return qmul(Rh, qinv(rig.WR[h]))

    def solve_arm(self, s, P, ov, target, pole, hand_D=None, palm=False):
        """IK paže: handslot (pravá) / dlaň (palm) / zápěstí do cíle; ov = override D"""
        rig = self.rig; n = rig.n
        ua, la, ha = n('upperarm_' + s), n('lowerarm_' + s), n('hand_' + s)
        root = P[ua]
        if s == 'r' and not palm: off = rig.WP[n('handslot.r')] - rig.WP[ha]
        elif palm: off = (rig.WP[n('middle_01_' + s)] - rig.WP[ha]) * 0.7
        else: off = np.zeros(3)
        r_ua = rig.WP[la] - rig.WP[ua]; r_la = rig.WP[ha] - rig.WP[la]
        wrist = target
        for _ in range(3):
            if hand_D is not None: wrist = target - qrot(hand_D, off)
            elbow = ik2(root, wrist, self.l_ua[s], self.l_la[s], pole)
            D_ua = qbetween(r_ua, elbow - root)
            # natočení kolem osy nadloktí: rovina lokte směrem k pólu
            D_la = qmul(qbetween(qrot(D_ua, r_la), wrist - elbow), D_ua)
            if hand_D is None:
                hD = D_la
                wrist_new = target - qrot(hD, off)
                if np.linalg.norm(wrist_new - wrist) < 1e-4: break
                wrist = wrist_new
            else: break
        ov['upperarm_' + s] = D_ua; ov['lowerarm_' + s] = D_la
        if hand_D is not None: ov['hand_' + s] = hand_D
        return ov

    def hold_target(self, P):
        n = self.rig.n; H = self.height
        ua = P[n('upperarm_r')]
        return np.array([ua[0] * 1.3, 0.55 * H, P[n('pelvis')][2] + 0.18 * H / 2.04])

    def hold_pose(self, own, tool):
        """pravá ruka drží nástroj svisle u boku (předpočítané rotace paže z make_grips)"""
        for k, v in self.hold_own.items(): own[k] = v
        self.ps.curl(own, 'r', 1.0, 1.0)

    def hold(self, t, tool):
        own = self.base({}, t)
        self.hold_pose(own, tool)
        sway = math.sin(2 * math.pi * t / 8.0)
        own['pelvis'] = qaxis(Z, 1.0 * sway)
        ps = self.ps
        ps.legs(own, 'l', 2, 4, -2, abd=2.0); ps.legs(own, 'r', 2, 4, -2, abd=2.0)
        return self.finish(own)

    def hold_walk(self, t, period, tool):
        own, _ = self.gait(t / period % 1.0, hold=True)
        self.hold_pose(own, tool)
        return self.finish(own)

    def frame_tool(self, up_dir, side_dir, tool):
        """natočení nástroje: model +Y (nebo -Y u vidlí) = up_dir, model -X = side_dir"""
        cfg = TOOLCFG[tool]
        ty = up_dir / np.linalg.norm(up_dir) * cfg['work_sign']
        tx = -side_dir; tx = tx - ty * (tx @ ty); tx /= np.linalg.norm(tx)
        return mat2q(np.stack([tx, ty, np.cross(tx, ty)], 1))

    def mow_state(self, ph):
        if ph < 0.62: return -1 + 2 * (0.5 - 0.5 * math.cos(math.pi * ph / 0.62))
        return 1 - 2 * (0.5 - 0.5 * math.cos(math.pi * (ph - 0.62) / 0.38))

    def mow_body(self, s):
        ps = self.ps; own = {}
        twist = 34 * s
        own['pelvis'] = qmul(qaxis(Y, twist * 0.35), qaxis(X, 6))
        own['spine_01'] = qmul(qaxis(Y, twist * 0.25), qaxis(X, 16))
        own['spine_02'] = qmul(qaxis(Y, twist * 0.2), qaxis(X, 12))
        own['spine_03'] = qmul(qaxis(Y, twist * 0.15), qaxis(X, 4))
        own['neck_01'] = qmul(qaxis(Y, -twist * 0.45), qaxis(X, -14))
        step = 0.5 + 0.5 * s
        ps.legs(own, 'l', 16 + 4 * step, 26, -8, abd=7)
        ps.legs(own, 'r', 2 - 4 * step, 22, -10, abd=-3)
        ps.curl(own, 'r', 1.0, 1.0); ps.curl(own, 'l', 1.0, 1.0)
        return own

    def mow_tool(self, P, s, tool='scythe'):
        """poloha úchopu (pravá ruka) a natočení kosy pro fázi švihu s ∈ [-1, 1]"""
        n = self.rig.n; H = self.height; k = self.grips[tool]['k']; cfg = TOOLCFG[tool]
        yaw = math.radians(50 * s - 12)
        fwd = np.array([math.sin(yaw), 0, math.cos(yaw)]); left = np.array([math.cos(yaw), 0, -math.sin(yaw)])
        pel = P[n('pelvis')]
        h = 0.50 * H
        grip = np.array([pel[0], h, pel[2]]) + fwd * 0.50 * H / 2.04 - left * 0.16 * H / 2.04
        sh = P[n('upperarm_r')]; reach = (self.l_ua['r'] + self.l_la['r']) * 0.97 + 0.10 * H / 2.04
        d = grip - sh
        if np.linalg.norm(d) > reach: grip = sh + d / np.linalg.norm(d) * reach
        h = grip[1]
        reach = (0.95 - cfg['work_grip'][1]) * k
        tip_h = 0.04 * H / 1.8
        e = math.asin(max(-0.95, min(0.95, (h - tip_h) / reach)))
        az = yaw - math.radians(40)
        down = np.array([math.sin(az) * math.cos(e), -math.sin(e), math.cos(az) * math.cos(e)])
        side = np.array([math.cos(az), 0, -math.sin(az)])
        return grip, self.frame_tool(down, side, tool)

    def mow(self, t, period, tool='scythe'):
        """sečení: trup se otáčí zprava doleva, ostří těsně nad zemí, pravá ruka na prostřední rukojeti, levá na horní"""
        rig = self.rig; n = rig.n
        s = self.mow_state(t / period % 1.0)
        own = self.mow_body(s)
        R, T, D, P = self.finish(own)
        grip, Rt = self.mow_tool(P, s, tool)
        slot, Rs = self.slot_for(grip, Rt, tool, 'work')
        ov = {}
        self.solve_arm('r', P, ov, slot, P[n('upperarm_r')] + np.array([-0.5, -0.3, -0.2]), self.hand_for_tool(Rt, tool, 'work'))
        top = grip + qrot(Rt, (TOOLCFG[tool]['work_left'] - TOOLCFG[tool]['work_grip']) * self.grips[tool]['k'])
        self.solve_arm('l', P, ov, top, P[n('upperarm_l')] + np.array([0.6, -0.3, 0.2]), None, palm=True)
        return self.finish(own, ov)

    def fork_state(self, ph):
        return bump(ph, 0.25, 0.12), bump(ph, 0.62, 0.11)

    def fork_body(self, dip, lift):
        ps = self.ps; own = {}
        own['spine_01'] = qmul(qaxis(X, 14 + 18 * dip - 8 * lift), qaxis(Y, 22 * lift - 10))
        own['spine_02'] = qmul(qaxis(X, 8 + 10 * dip), qaxis(Y, 10 * lift - 5))
        own['neck_01'] = qaxis(X, -10 - 14 * dip)
        ps.legs(own, 'l', 22 + 12 * dip, 22 + 30 * dip, -10 - 6 * dip, abd=6)
        ps.legs(own, 'r', 4 + 10 * dip, 16 + 30 * dip, -12 - 6 * dip, abd=-2)
        ps.curl(own, 'r', 1.0, 1.0); ps.curl(own, 'l', 1.0, 1.0)
        return own

    def fork_tool(self, P, dip, lift, tool='pitchfork'):
        n = self.rig.n; H = self.height; k = self.grips[tool]['k']; cfg = TOOLCFG[tool]
        yaw = math.radians(12 + 34 * lift)
        fwd = np.array([math.sin(yaw), 0, math.cos(yaw)]); left = np.array([math.cos(yaw), 0, -math.sin(yaw)])
        pel = P[n('pelvis')]
        h = (0.47 - 0.05 * dip + 0.12 * lift) * H
        grip = np.array([pel[0], h, pel[2]]) + fwd * 0.16 * H / 2.04 - left * 0.15 * H / 2.04
        reach = (cfg['work_grip'][1] + 0.95) * k
        tip_h = 0.16 * H / 1.8
        e_dip = math.asin(max(-0.95, min(0.95, (h - tip_h) / reach)))
        e = (1 - lift) * e_dip * (0.55 + 0.45 * dip) - lift * math.radians(12)
        down = np.array([math.sin(yaw) * math.cos(e), -math.sin(e), math.cos(yaw) * math.cos(e)])
        return grip, self.frame_tool(down, left, tool)

    def fork(self, t, period, tool='pitchfork'):
        """nabírání vidlemi: předklon, hroty k zemi, zvednutí a hod doleva"""
        rig = self.rig; n = rig.n
        dip, lift = self.fork_state(t / period % 1.0)
        own = self.fork_body(dip, lift)
        R, T, D, P = self.finish(own)
        grip, Rt = self.fork_tool(P, dip, lift, tool)
        slot, Rs = self.slot_for(grip, Rt, tool, 'work')
        ov = {}
        self.solve_arm('r', P, ov, slot, P[n('upperarm_r')] + np.array([-0.5, -0.3, -0.3]), self.hand_for_tool(Rt, tool, 'work'))
        other = grip + qrot(Rt, (TOOLCFG[tool]['work_left'] - TOOLCFG[tool]['work_grip']) * self.grips[tool]['k'])
        self.solve_arm('l', P, ov, other, P[n('upperarm_l')] + np.array([0.5, -0.5, -0.1]), None, palm=True)
        return self.finish(own, ov)


# ------------------------------------------------------------------ úchop (GRIP)
# hold = nesení (pěst kolem násady, nástroj svisle), work = práce (kosa: prostřední rukojeť, vidle: konec násady)
TOOLCFG = {
    'scythe': {'len': 1.90, 'hold_up': +1, 'hold_grip': np.array([0.31, 0.0, 0.0]), 'work_sign': +1,
               'work_grip': np.array([0.33, -0.62, 0.0]), 'work_left': np.array([0.47, -0.88, 0.0])},
    'pitchfork': {'len': 1.50, 'hold_up': -1, 'hold_grip': np.array([0.0, 0.0, -0.077]), 'work_sign': -1,
                  'work_grip': np.array([0.0, 0.80, -0.077]), 'work_left': np.array([0.0, 0.54, -0.077])},
}


def make_grips(rig, char_fit):
    """úchopy pro nástroje: q (natočení vůči handslot.r), p (posun, jednotky postavy), k (měřítko modelu nástroje)"""
    height = rig.WP[rig.n('head')][1] / 0.9
    s_c = char_fit / height
    grips = {t: {'k': c['len'] / s_c / TOOL_RAW,
                 'hold': {'q': np.array([0, 0, 0, 1.0]), 'p': np.zeros(3)},
                 'work': {'q': np.array([0, 0, 0, 1.0]), 'p': np.zeros(3)}} for t, c in TOOLCFG.items()}
    clips = Clips(rig, grips)
    n = rig.n
    # --- nesení: IK pravé paže k bodu vedle nohy, ruka pokračuje předloktím
    own = clips.base({}, 0.0, breath=False)
    R, T, D, P = rig.pose(own)
    target = clips.hold_target(P)
    ov = clips.solve_arm('r', P, {}, target, P[n('upperarm_r')] + np.array([-0.3, -0.2, -0.6]), None)
    R, T, D, P = rig.pose(own, ov)
    par = lambda nm: D[rig.par[n(nm)]]
    clips.hold_own = {'upperarm_r': qmul(qinv(par('upperarm_r')), ov['upperarm_r']),
                      'lowerarm_r': qmul(qinv(ov['upperarm_r']), ov['lowerarm_r'])}
    hs = n('handslot.r'); Rs = qmul(D[hs], rig.WR[hs])
    for tool, c in TOOLCFG.items():
        k = grips[tool]['k']
        Rt = np.array([0, 0, 0, 1.0]) if c['hold_up'] > 0 else qaxis(Z, 180)
        gp = c['hold_grip'].copy()
        bottom = -0.95 if c['hold_up'] > 0 else 0.95
        gp[1] = bottom + c['hold_up'] * (P[hs][1] - 0.01) / k
        gp[1] = max(-0.85, min(0.85, gp[1]))
        c['hold_grip'] = gp
        O = P[hs] - qrot(Rt, gp * k)
        grips[tool]['hold'] = {'q': qmul(qinv(Rs), Rt), 'p': qrot(qinv(Rs), O - P[hs])}
    # --- práce: úchop ze střední fáze pohybu, ruka pokračuje předloktím
    for tool, fn in (('scythe', 'mow'), ('pitchfork', 'fork')):
        if fn == 'mow':
            own = clips.mow_body(0.0); R, T, D, P = clips.finish(own); grip, Rt = clips.mow_tool(P, 0.0, tool)
        else:
            own = clips.fork_body(0.5, 0.0); R, T, D, P = clips.finish(own); grip, Rt = clips.fork_tool(P, 0.5, 0.0, tool)
        ov = clips.solve_arm('r', P, {}, grip, P[n('upperarm_r')] + np.array([-0.5, -0.3, -0.2]), None)
        R, T, D, P2 = clips.finish(own, ov)
        Rs = qmul(D[hs], rig.WR[hs])
        O = grip - qrot(Rt, TOOLCFG[tool]['work_grip'] * grips[tool]['k'])
        grips[tool]['work'] = {'q': qmul(qinv(Rs), Rt), 'p': qrot(qinv(Rs), O - P2[hs])}
    return grips, clips


# ------------------------------------------------------------------ zápis animací
CLIPS = [  # jméno, délka, fps, funkce
    ('Farm_Idle', 8.0, 15, lambda c, t: c.idle(t)),
    ('Farm_Walk', 1.08, 30, lambda c, t: c.walk(t, 1.08)),
    ('Farm_Carry', 1.16, 30, lambda c, t: c.walk(t, 1.16, carry=True)),
    ('Farm_Run', 0.70, 30, lambda c, t: c.run(t, 0.70)),
    ('Farm_Hold', 8.0, 15, lambda c, t: c.hold(t, 'scythe')),
    ('Farm_HoldWalk', 1.08, 30, lambda c, t: c.hold_walk(t, 1.08, 'scythe')),
    ('Farm_Mow', 1.6, 30, lambda c, t: c.mow(t, 1.6)),
    ('Farm_Fork', 1.5, 30, lambda c, t: c.fork(t, 1.5)),
]
FIT = {'man': 1.8, 'woman': 1.68}


def bake(rig, clips, name, length, fps, fn):
    n = int(round(length * fps)) + 1
    ts = np.linspace(0, length, n)
    frames = [fn(clips, t) for t in ts]
    # spojitost kvaternionů
    Rs = np.stack([f[0] for f in frames]); Ts = np.stack([f[1] for f in frames])
    for k in range(1, n):
        flip = (Rs[k] * Rs[k - 1]).sum(1) < 0; Rs[k][flip] *= -1
    return ts, Rs, Ts


def process(name, preview=None):
    path = os.path.join(PEOPLE, name + '.glb')
    g = GLB(path); j = g.j; rig = Rig(g)
    prim = j['meshes'][0]['primitives'][0]
    extras = j.setdefault('asset', {}).setdefault('extras', {})
    P = g.acc(prim['attributes']['POSITION']).astype(float)
    I = g.acc(prim['indices']).reshape(-1, 3).astype(int)
    if extras.get('lef_weights_fixed') != FIX_VERSION:
        J = g.acc(prim['attributes']['JOINTS_0']).astype(int); W = g.acc(prim['attributes']['WEIGHTS_0']).astype(float)
        J2, W2, nm = fix_weights(rig, P, I, J, W)
        g.write_acc(prim['attributes']['JOINTS_0'], J2); g.write_acc(prim['attributes']['WEIGHTS_0'], W2)
        extras['lef_weights_fixed'] = FIX_VERSION
        print(name, 'váhy opraveny, vyhlazeno', nm, 'vrcholů')
    fit = FIT['woman' if name.startswith('woman') else 'man']
    grips, clips = make_grips(rig, fit)
    j['animations'] = [a for a in j['animations'] if not a['name'].startswith('Farm_')]
    bones = [i for i in rig.joints if not j['nodes'][i]['name'].startswith(('eyeball', 'lid'))]
    pel = rig.n('pelvis')
    for cname, length, fps, fn in CLIPS:
        ts, Rs, Ts = bake(rig, clips, cname, length, fps, fn)
        ia = g.add_data(ts.reshape(-1, 1), 5126, 'SCALAR', minmax=True)
        samplers = []; channels = []
        for b in bones:
            oa = g.add_data(Rs[:, b, :], 5126, 'VEC4')
            samplers.append({'input': ia, 'output': oa, 'interpolation': 'LINEAR'})
            channels.append({'sampler': len(samplers) - 1, 'target': {'node': b, 'path': 'rotation'}})
        oa = g.add_data(Ts[:, pel, :], 5126, 'VEC3')
        samplers.append({'input': ia, 'output': oa, 'interpolation': 'LINEAR'})
        channels.append({'sampler': len(samplers) - 1, 'target': {'node': pel, 'path': 'translation'}})
        j['animations'].append({'name': cname, 'samplers': samplers, 'channels': channels})
    g.compact()
    out = {}
    for tool, gr in grips.items():
        out[tool] = {'k': round(float(gr['k']), 4)}
        for mode in ('hold', 'work'):
            x, y, z = euler_zyx(gr[mode]['q'])
            out[tool][mode] = {'rot': [round(x, 2), round(y, 2), round(z, 2)], 'pos': [round(float(v), 4) for v in gr[mode]['p']]}
    extras['lef_grip'] = out
    g.save(path)
    print(name, 'animace', [c[0] for c in CLIPS], 'úchop', out)
    if preview: render_preview(name, preview)
    return out


# ------------------------------------------------------------------ náhled (software, bez enginu)
def render_preview(name, outdir):
    from PIL import Image, ImageDraw
    os.makedirs(outdir, exist_ok=True)
    g = GLB(os.path.join(PEOPLE, name + '.glb')); j = g.j; rig = Rig(g)
    prim = j['meshes'][0]['primitives'][0]
    P = g.acc(prim['attributes']['POSITION']).astype(float); UV = g.acc(prim['attributes']['TEXCOORD_0']).astype(float)
    Jn = g.acc(prim['attributes']['JOINTS_0']).astype(int); W = g.acc(prim['attributes']['WEIGHTS_0']).astype(float)
    I = g.acc(prim['indices']).reshape(-1, 3).astype(int)
    sk = j['skins'][0]; IB = g.acc(sk['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
    texi = j['images'][j['textures'][j['materials'][prim.get('material', 0)]['pbrMetallicRoughness']['baseColorTexture']['index']]['source']]
    bv = j['bufferViews'][texi['bufferView']]
    tex = np.asarray(Image.open(io.BytesIO(bytes(g.bin[bv['byteOffset']:bv['byteOffset'] + bv['byteLength']]))).convert('RGB').resize((512, 512)))
    grip = j['asset']['extras']['lef_grip']
    tools = {}
    for tname in ('scythe', 'pitchfork'):
        tg = GLB(os.path.join(TOOLS, tname + '.glb')); tp = tg.j['meshes'][0]['primitives'][0]
        tb = tg.j['bufferViews'][tg.j['images'][tg.j['textures'][tg.j['materials'][tp.get('material', 0)]['pbrMetallicRoughness']['baseColorTexture']['index']]['source']]['bufferView']]
        tt = np.asarray(Image.open(io.BytesIO(bytes(tg.bin[tb.get('byteOffset', 0):tb.get('byteOffset', 0) + tb['byteLength']]))).convert('RGB').resize((256, 256)))
        tools[tname] = (tg.acc(tp['attributes']['POSITION']).astype(float), tg.acc(tp['attributes']['TEXCOORD_0']).astype(float), tg.acc(tp['indices']).reshape(-1, 3).astype(int), tt)
    anims = {a['name']: a for a in j['animations']}

    def sample(an, t):
        T, R = rig.T.copy(), rig.R.copy()
        a = anims[an]
        for ch in a['channels']:
            sm = a['samplers'][ch['sampler']]; ti = g.acc(sm['input'])[:, 0]; v = g.acc(sm['output']).astype(float)
            k = int(np.clip(np.searchsorted(ti, t) - 1, 0, len(ti) - 2)); u = float(np.clip((t - ti[k]) / (ti[k + 1] - ti[k]), 0, 1))
            x = v[k] * (1 - u) + v[k + 1] * u
            if ch['target']['path'] == 'rotation': R[ch['target']['node']] = x / np.linalg.norm(x)
            else: T[ch['target']['node']] = x
        return T, R

    def skin(T, R):
        WP, WR = rig.fk(T, R)
        M = np.zeros((len(rig.joints), 4, 4))
        for k, jn in enumerate(rig.joints):
            G = np.eye(4); G[:3, :3] = qmat(WR[jn]); G[:3, 3] = WP[jn]; M[k] = G @ IB[k]
        Ph = np.c_[P, np.ones(len(P))]; out = np.zeros_like(P)
        for c in range(4): out += W[:, c:c + 1] * np.einsum('nij,nj->ni', M[Jn[:, c]], Ph)[:, :3]
        return out, WP, WR

    def draw(polys, yaw, size=(420, 640), center=(0, 1.0, 0), scale=None):
        img = Image.new('RGB', size, (205, 225, 240)); d = ImageDraw.Draw(img)
        c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
        Rm = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
        scale = scale or size[1] / 2.4
        allf = []
        for V, Ii, uv, tx in polys:
            Xv = V @ Rm.T
            a, b, cc = Xv[Ii[:, 0]], Xv[Ii[:, 1]], Xv[Ii[:, 2]]
            nr = np.cross(b - a, cc - a); nr /= (np.linalg.norm(nr, axis=1)[:, None] + 1e-12)
            dep = (a[:, 2] + b[:, 2] + cc[:, 2]) / 3
            u = (uv[Ii[:, 0]] + uv[Ii[:, 1]] + uv[Ii[:, 2]]) / 3; ts = tx.shape[0] - 1
            ti = np.clip((u * ts).astype(int), 0, ts); col = tx[ti[:, 1], ti[:, 0]].astype(float)
            L = np.array([0.4, 0.8, 0.6]); L /= np.linalg.norm(L)
            col = np.clip(col * (0.35 + 0.65 * np.abs(nr @ L))[:, None], 0, 255).astype(np.uint8)
            px = (Xv[:, 0] - center[0]) * scale + size[0] / 2; py = size[1] - 20 - (Xv[:, 1]) * scale
            allf.append((dep, px, py, Ii, col))
        deps = np.concatenate([f[0] for f in allf]); src = np.concatenate([np.full(len(f[0]), i) for i, f in enumerate(allf)])
        idx = np.concatenate([np.arange(len(f[0])) for f in allf])
        for o in np.argsort(deps):
            dep, px, py, Ii, col = allf[src[o]]; t = Ii[idx[o]]
            d.polygon([(px[t[0]], py[t[0]]), (px[t[1]], py[t[1]]), (px[t[2]], py[t[2]])], fill=tuple(col[idx[o]]))
        d.line([(0, size[1] - 20), (size[0], size[1] - 20)], fill=(90, 90, 90))
        return img

    def tool_mesh(tname, mode, WP, WR):
        tg = grip[tname][mode]; Pm, uv, Ii, tx = tools[tname]
        hs = rig.n('handslot.r')
        q = zyx_q(*tg['rot'])
        V = qrot(np.broadcast_to(WR[hs], (len(Pm), 4)), qrot(np.broadcast_to(q, (len(Pm), 4)), Pm * grip[tname]['k']) + np.array(tg['pos'])) + WP[hs]
        return (V, Ii, uv, tx)

    shots = [('Farm_Idle', [0.0], None, (0, 90)), ('Farm_Walk', [0, 0.18, 0.36, 0.54, 0.72, 0.9], None, (90,)),
             ('Farm_Run', [0, 0.12, 0.24, 0.36, 0.48, 0.6], None, (90,)), ('Farm_Carry', [0.0, 0.3], None, (90,)),
             ('Farm_Hold', [0.0], 'scythe', (0, 90, 35)), ('Farm_HoldWalk', [0.0, 0.27, 0.54], 'scythe', (60,)),
             ('Farm_Mow', [0, 0.25, 0.5, 0.75, 1.0, 1.25], 'scythe', (20,)), ('Farm_Mow', [0, 0.5, 1.0], 'scythe', (100,)),
             ('Farm_Fork', [0, 0.35, 0.75, 1.0], 'pitchfork', (60,))]
    rows = []
    for an, times, tool, yaws in shots:
        ims = []
        for t in times:
            T, R = sample(an, t); V, WP, WR = skin(T, R)
            polys = [(V, I, UV, tex)]
            if tool: polys.append(tool_mesh(tool, 'work' if an in ('Farm_Mow', 'Farm_Fork') else 'hold', WP, WR))
            for y in yaws: ims.append(draw(polys, y))
        row = Image.new('RGB', (420 * len(ims), 640))
        for i, im in enumerate(ims): row.paste(im, (420 * i, 0))
        row.save(os.path.join(outdir, '%s_%s.png' % (name, an + ('' if yaws[0] != 100 else '_bok'))))
    print('náhled', outdir)


def write_grips_lua():
    """Assets/Scripts/lef/grips.lua: úchopy nářadí pro každý model postavy (čteno z asset.extras.lef_grip)"""
    lines = ['-- vygenerováno: tools/lef_people_anim.py (neupravovat ručně)',
             '-- úchop nářadí v kosti handslot.r: scale = měřítko modelu nástroje v jednotkách postavy,',
             '-- hold = nesení (nástroj svisle u boku), work = práce (sečení / nabírání); pos a rot jako entity.set_position / set_rotation',
             'return {']
    for m in MODELS:
        g = GLB(os.path.join(PEOPLE, m + '.glb'))
        gr = g.j['asset']['extras']['lef_grip']
        lines.append('    ["Models/people/%s.glb"] = {' % m)
        for tool in sorted(gr):
            t = gr[tool]
            f = lambda v: ', '.join('%.4f' % x for x in v)
            lines.append('        %s = { scale = %.4f, hold = { pos = { %s }, rot = { %s } }, work = { pos = { %s }, rot = { %s } } },'
                         % (tool, t['k'], f(t['hold']['pos']), f(t['hold']['rot']), f(t['work']['pos']), f(t['work']['rot'])))
        lines.append('    },')
    lines.append('}')
    out = os.path.join(HERE, '..', 'Assets', 'Scripts', 'lef', 'grips.lua')
    open(out, 'w').write('\n'.join(lines) + '\n')
    print('zapsáno', out)


if __name__ == '__main__':
    args = sys.argv[1:]; prev = None
    if '--preview' in args:
        i = args.index('--preview'); prev = args[i + 1]; del args[i:i + 2]
    only_preview = '--only-preview' in args
    args = [a for a in args if a != '--only-preview']
    for m in (args or MODELS):
        if only_preview: render_preview(m, prev)
        else: process(m, prev)
    if not only_preview: write_grips_lua()
