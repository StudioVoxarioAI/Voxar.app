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
FINGER_VERSION = 2
TORSO_VERSION = 3

# úchop nářadí v pravé ruce: natočení nástroje vůči kosti handslot.r (stupně, pořadí jako engine: Rz*Ry*Rx)
# a bod úchopu na nástroji (souřadnice modelu nástroje). Stejné hodnoty používá main.lua (G.GRIP).
GRIP_POINT = {'scythe': np.array([0.0, 0.10, 0.0]), 'pitchfork': np.array([0.0, -0.35, 0.0])}
TOOL_LEN = {'scythe': 1.70, 'pitchfork': 1.45}      # délka nástroje ve světě (m)
# kolečko (Models/tools/wheelbarrow.glb ve hře, fit 0,72 m): rukojeti 0,522 m od sebe, poloměr 2,6 cm
BARROW_SIDE_M, BARROW_R_M, BARROW_FWD_M = 0.261, 0.026, 0.30
HANDLE_R = 0.026                                      # poloměr násady / rukojetí nástrojů (jednotky modelu nástroje)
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


def strip_false_limb_weights(rig, P, I, J, W, margin=0.12):
    """Automatické váhy dají bokům mikiny váhu předloktí (paže v klidu visí u těla) a lemu mikiny váhu stehna –
    zvednutá paže nebo vykročení pak látku trhá. Vrchol smí mít váhu končetiny, jen když je ke končetině blízko
    i po povrchu sítě (geodeticky), ne jen vzduchem: bok mikiny je k předloktí po látce daleko (přes rameno)."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import dijkstra
    from scipy.spatial import cKDTree
    names = [rig.g.j['nodes'][jj]['name'] for jj in rig.joints]
    nj = len(names)
    D = np.zeros((len(P), nj)); np.add.at(D, (np.repeat(np.arange(len(P)), 4), J.ravel()), W.ravel())
    # svaření vrcholů se stejnou polohou (švy UV), aby geodetika prošla přes švy
    key = np.round(P / 1e-5).astype(np.int64)
    _, wid, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    inv = inv.ravel(); nw = len(wid)
    E = np.concatenate([I[:, [0, 1]], I[:, [1, 2]], I[:, [2, 0]]])
    a, b = inv[E[:, 0]], inv[E[:, 1]]
    ok = a != b
    a, b = a[ok], b[ok]
    L = np.linalg.norm(P[wid[a]] - P[wid[b]], axis=1) + 1e-6
    G = coo_matrix((L, (a, b)), shape=(nw, nw)).tocsr()
    hip_y = rig.WP[rig.n('thigh_l')][1]
    total = 0
    for sd in 'lr':
        arm = [k for k, nm in enumerate(names) if nm.endswith('_' + sd) and any(nm.startswith(p_) for p_ in
               ('upperarm', 'lowerarm', 'hand', 'thumb', 'index', 'middle', 'ring', 'pinky'))]
        fore = [k for k in arm if not names[k].startswith('upperarm')]
        leg = [k for k, nm in enumerate(names) if nm.endswith('_' + sd) and any(nm.startswith(p_) for p_ in ('thigh', 'calf', 'foot', 'ball'))]
        for cols, seedmask in ((arm, D[:, fore].sum(1) >= 0.6),
                               (leg, (D[:, leg].sum(1) >= 0.9) & (P[:, 1] < hip_y - 0.15))):
            seeds = np.unique(inv[np.where(seedmask)[0]])
            if len(seeds) == 0: continue
            cand = np.where(D[:, cols].sum(1) > 0.01)[0]
            ge = dijkstra(G, directed=False, indices=seeds, min_only=True, limit=1.5)[inv[cand]]
            eu, _ = cKDTree(P[wid[seeds]]).query(P[cand])
            # plynulý přechod: od rozdílu margin váha končetiny mizí, do 2× margin úplně
            f = np.clip((ge - eu - margin) / margin, 0.0, 1.0)
            f[~np.isfinite(ge)] = 1.0
            sel = f > 0
            if not sel.any(): continue
            vi = cand[sel]
            D[np.ix_(vi, cols)] *= (1.0 - f[sel])[:, None]
            total += len(vi)
    s_ = D.sum(1, keepdims=True)
    # vrchol, kterému nic nezbylo (nemělo by nastat), dostane páteř
    empty = s_[:, 0] < 1e-6
    if empty.any(): D[empty, names.index('spine_01')] = 1.0
    top = np.argsort(-D, 1)[:, :4]
    Wn = np.take_along_axis(D, top, 1); Wn /= Wn.sum(1, keepdims=True)
    return top, Wn, total


def smooth_torso_weights(rig, P, J, W, I=None, iters=40):
    """Mikina / košile: automatické váhy trupu mají skokové pásy mezi kostmi páteře, paží a stehen – síť AI modelu
    je jedna plocha (rukáv srostlý s bokem, lem se džínami), takže při kroucení trupu (sečení) a kroku se látka trhá.
    1) Váha stehna nad kyčelním kloubem plynule mizí (lem mikiny jde s pánví, ne se stehnem).
    2) Váhy trupu, nadloktí a stehen se vyhladí PO POVRCHU sítě (sousedé po hranách, švy UV svařené) – přes hranici
       trup/paže/stehno, ale ne vzduchem mezi paží a bokem."""
    from scipy.sparse import coo_matrix, diags
    names = [rig.g.j['nodes'][jj]['name'] for jj in rig.joints]
    nj = len(names)
    D = np.zeros((len(P), nj)); np.add.at(D, (np.repeat(np.arange(len(P)), 4), J.ravel()), W.ravel())
    def cols(pred): return [k for k, nm in enumerate(names) if pred(nm)]
    torso = cols(lambda nm: nm in ('pelvis', 'spine_01', 'spine_02', 'spine_03', 'neck_01', 'clavicle_l', 'clavicle_r'))
    allg = sorted(set(torso + cols(lambda nm: nm.startswith(('upperarm', 'thigh')))))
    # 1) stehno nad kyčlí -> pánev
    hip_y = rig.WP[rig.n('thigh_l')][1]; span = 0.10 * (hip_y / 1.10)
    keep = np.clip(1.0 - (P[:, 1] - (hip_y - 0.03 * hip_y / 1.10)) / span, 0.0, 1.0)
    pel = names.index('pelvis')
    for k in cols(lambda nm: nm.startswith('thigh')):
        moved = D[:, k] * (1.0 - keep); D[:, k] -= moved; D[:, pel] += moved
    other = [k for k in range(nj) if k not in allg]
    mask = D[:, other].sum(1) < 0.05
    # 2) svaření a graf sítě
    key = np.round(P / 1e-5).astype(np.int64)
    _, wid, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    inv = inv.ravel(); nw = len(wid)
    E = np.concatenate([I[:, [0, 1]], I[:, [1, 2]], I[:, [2, 0]]])
    a, b = inv[E[:, 0]], inv[E[:, 1]]; ok = a != b; a, b = a[ok], b[ok]
    A = coo_matrix((np.ones(len(a) * 2), (np.r_[a, b], np.r_[b, a])), shape=(nw, nw)).tocsr()
    A.data[:] = 1.0
    deg = np.asarray(A.sum(1)).ravel(); An = diags(1.0 / np.maximum(deg, 1)) @ A
    Dw = D[wid][:, allg]
    mw = np.zeros(nw, bool); np.logical_or.at(mw, inv, mask)
    mw &= np.bincount(inv, weights=mask.astype(float), minlength=nw) == np.bincount(inv, minlength=nw)
    for _ in range(iters):
        Dn = 0.5 * Dw + 0.5 * (An @ Dw)
        Dw[mw] = Dn[mw]
    upd = mask & mw[inv]
    D[np.ix_(np.where(upd)[0], allg)] = Dw[inv[upd]]
    top = np.argsort(-D, 1)[:, :4]
    Wn = np.take_along_axis(D, top, 1); Wn /= Wn.sum(1, keepdims=True)
    return top, Wn, int(upd.sum())


def rerig_fingers(g, rig, P, I, J, W, debug=None):
    """Automatický rig má kosti prstů zhruba 3x kratší než prsty sítě a celou ruku přivázanou jen ke kosti ruky,
    takže prsty nejdou ohnout. Prsty se najdou na síti (průmět hřbetu ruky: v každém řádku úseky siluety,
    sledované od konečků k dlani, dokud se nespojí), klouby 01/02/03 se přesunou na osu skutečného prstu
    (upraví se posun uzlu a inverzní matice vazby) a vrcholy prstů dostanou váhy článků s plynulým přechodem."""
    from PIL import Image, ImageDraw
    j = g.j; WP = rig.WP; n = rig.n
    jn = {j['nodes'][jj]['name']: k for k, jj in enumerate(rig.joints)}
    nj = len(rig.joints)
    D = np.zeros((len(P), nj)); np.add.at(D, (np.repeat(np.arange(len(P)), 4), J.ravel()), W.ravel())
    sk = j['skins'][0]; IBa = sk['inverseBindMatrices']; IB = g.acc(IBa).reshape(-1, 4, 4).copy()
    newpos = {}; stats = []
    for s in 'lr':
        hk = jn['hand_' + s]; h = WP[n('hand_' + s)]
        cand = np.where((D[:, hk] > 0.3) & (np.linalg.norm(P - h, axis=1) < 0.3))[0]
        V = P[cand]
        fax = WP[n('middle_01_' + s)] - h; fax /= np.linalg.norm(fax)
        lat = WP[n('pinky_01_' + s)] - WP[n('index_01_' + s)]; lat -= fax * (lat @ fax); lat /= np.linalg.norm(lat)
        nrm = np.cross(fax, lat)
        A = (V - h) @ fax; Lt = (V - h) @ lat
        loc = {v: i for i, v in enumerate(cand)}
        tri = np.array([[loc[v] for v in t] for t in I if t[0] in loc and t[1] in loc and t[2] in loc])

        def find_tracks(U, res, use):
            """úseky siluety v řádcích (osa prstů) sledované od konečků k dlani; use = maska vrcholů k vykreslení"""
            a_lo = A.min(); u_lo = U.min() - 0.002
            Wd = int((U.max() - u_lo) / res) + 6; Hd = int((A.max() - a_lo) / res) + 6
            img = Image.new('L', (Wd, Hd), 0); dr = ImageDraw.Draw(img)
            for t in tri:
                if use[t].all(): dr.polygon([((U[v] - u_lo) / res, (A[v] - a_lo) / res) for v in t], fill=255)
            M = np.asarray(img) > 0
            tracks = []
            for row in range(Hd - 1, -1, -1):
                xs = np.where(np.diff(np.r_[0, M[row].astype(int), 0]) != 0)[0].reshape(-1, 2)
                runs = [(a_, b_ - 1) for a_, b_ in xs if b_ - a_ >= 2]
                hit = {}
                for ri, (x0, x1) in enumerate(runs):
                    hit[ri] = [ti for ti, tr in enumerate(tracks) if tr['alive'] and row + 1 in tr['rows']
                               and not (x1 < tr['rows'][row + 1][0] - 1 or x0 > tr['rows'][row + 1][1] + 1)]
                for ri, ov in hit.items():
                    if len(ov) == 0: tracks.append({'rows': {row: runs[ri]}, 'alive': True, 'palm': False})
                    elif len(ov) == 1 and sum(1 for o in hit.values() if ov[0] in o) == 1:
                        tr = tracks[ov[0]]; x0, x1 = runs[ri]; px0, px1 = tr['rows'][row + 1]
                        ws = sorted(b_ - a_ + 1 for a_, b_ in tr['rows'].values()); wm = ws[len(ws) // 2]
                        if not tr['palm'] and len(tr['rows']) >= 6 and (x1 - x0 + 1) > 1.6 * wm:
                            # přilepil se sousední prst: stará stopa drží svou šířku, zbytek je nový prst
                            if x1 - px1 > px0 - x0:
                                tr['rows'][row] = (x0, px1); tracks.append({'rows': {row: (px1 + 1, x1)}, 'alive': True, 'palm': False})
                            else:
                                tr['rows'][row] = (px0, x1); tracks.append({'rows': {row: (x0, px0 - 1)}, 'alive': True, 'palm': False})
                        else: tr['rows'][row] = runs[ri]
                    elif (len(ov) == 2 and not any(tracks[t]['palm'] for t in ov)
                          and all(sum(1 for o in hit.values() if t in o) == 1 for t in ov)
                          and runs[ri][1] - runs[ri][0] <= 1.35 * sum(tracks[t]['rows'][row + 1][1] - tracks[t]['rows'][row + 1][0] + 1 for t in ov)):
                        # dva prsty se jen dotýkají: úsek se rozdělí mezi ně
                        a_t, b_t = sorted(ov, key=lambda t: tracks[t]['rows'][row + 1][0])
                        sp = (tracks[a_t]['rows'][row + 1][1] + tracks[b_t]['rows'][row + 1][0]) / 2
                        tracks[a_t]['rows'][row] = (runs[ri][0], int(sp)); tracks[b_t]['rows'][row] = (int(sp) + 1, runs[ri][1])
                    else:
                        for ti in ov: tracks[ti]['alive'] = False
                        tracks.append({'rows': {row: runs[ri]}, 'alive': True, 'palm': True})
                for tr in tracks:
                    if tr['alive'] and row not in tr['rows']: tr['alive'] = False
            tracks = [tr for tr in tracks if not tr['palm'] and len(tr['rows']) * res > 0.012]
            tracks.sort(key=lambda tr: -len(tr['rows']))
            rowv = np.clip(((A - a_lo) / res).astype(int), 0, Hd - 1); colv = (U - u_lo) / res
            find_tracks.last = (M, a_lo, u_lo, rowv, colv)
            for tr in tracks:
                tr['rowv'], tr['colv'] = rowv, colv
                rr = sorted(tr['rows']); tr['tipA'] = a_lo + rr[-1] * res
                x0, x1 = tr['rows'][rr[len(rr) // 2]]; tr['u'] = u_lo + (x0 + x1) / 2 * res
            return tracks

        th = WP[n('thumb_03_' + s)]
        allv = np.ones(len(cand), bool)
        fingers = thumb = None
        for res in (0.0005, 0.0003, 0.0002):
            tracks = find_tracks(Lt, res, allv)[:5]
            if len(tracks) == 5:
                ti = int(np.argmin([abs(tr['u'] - (th - h) @ lat) + abs(tr['tipA'] - (th - h) @ fax) for tr in tracks]))
                thumb = tracks.pop(ti)
            elif len(tracks) == 4:
                srt = sorted(tracks, key=lambda tr: tr['u']); med = np.median([tr['tipA'] for tr in srt[1:]])
                if srt[0]['tipA'] < med - 0.35 * (med - (WP[n('middle_01_' + s)] - h) @ fax):
                    thumb = srt[0]; tracks = srt[1:]
            if os.environ.get('LEF_DEBUG'): print('   ', s, res, len(tracks), [round(len(tr['rows']) * res, 3) for tr in tracks], [round(tr['tipA'], 3) for tr in tracks])
            if len(tracks) == 4: fingers = sorted(tracks, key=lambda tr: tr['u']); break
            thumb = None
        if fingers is None:
            # prsty k sobě přitisknuté po celé délce: pás prstů (bez palce) se v každém řádku dělí na 4 stejné díly
            res = 0.0005
            tracks = find_tracks(Lt, res, allv)[:5]
            M, a_lo, u_lo, rowv, colv = find_tracks.last
            thumb = min(tracks, key=lambda tr: abs(tr['u'] - (th - h) @ lat) + abs(tr['tipA'] - (th - h) @ fax)) if tracks else None
            if thumb is not None and not (thumb['tipA'] < max(tr['tipA'] for tr in tracks) - 0.03): thumb = None
            # kořeny prstů podle sítě (kosti prstů jsou u těchto modelů posunuté ke konečkům): dlaň tvoří
            # ~53 % délky ruky od zápěstí ke konečkům
            a_tip = A.max()
            web = int((0.53 * a_tip - a_lo) / res)
            fingers = [{'rows': {}, 'rowv': rowv, 'colv': colv} for _ in range(4)]
            tside = (thumb['u'] - u_lo) / res if thumb else None
            for row in range(web, M.shape[0]):
                xs = np.where(M[row])[0]
                if thumb and row in thumb['rows']:
                    t0, t1 = thumb['rows'][row]; xs = xs[(xs < t0 - 1) | (xs > t1 + 1)]
                if len(xs) < 8: continue
                x0, x1 = xs.min(), xs.max(); wq = (x1 - x0 + 1) / 4
                for k in range(4): fingers[k]['rows'][row] = (int(x0 + k * wq), int(x0 + (k + 1) * wq) - 1)
            fingers = [f for f in fingers if f['rows']]
            if len(fingers) != 4 or len(fingers[0]['rows']) * res < 0.02:
                print('  prsty %s: nenalezeny, přeskakuji' % s); continue
            # pořadí ukazováček -> malíček (lat míří od ukazováčku k malíčku)
            print('  prsty %s: přitisknuté, dělení na 4 díly' % s)
        lab = np.full(len(cand), -1); uu = np.zeros(len(cand))

        def members(tr):
            rowv, colv = tr['rowv'], tr['colv']
            return np.array([(rv in tr['rows'] and tr['rows'][rv][0] - 1.5 <= c <= tr['rows'][rv][1] + 1.5) for rv, c in zip(rowv, colv)])

        def chain(f, tr):
            fi = np.where(members(tr) & (lab < 0))[0]
            if len(fi) < 20: return False
            Vf = V[fi]; c0 = Vf.mean(0); _, _, vt = np.linalg.svd(Vf - c0); ax = vt[0]
            if f == 'thumb':
                far = Vf[np.argmax(np.linalg.norm(Vf - WP[n('thumb_01_' + s)], axis=1))]
                if (far - c0) @ ax < 0: ax = -ax
            elif ax @ fax < 0: ax = -ax
            tpar = (Vf - c0) @ ax; t_tip = tpar.max(); t_web = tpar.min(); Lv = t_tip - t_web
            if f == 'thumb':
                base = c0 + ax * t_web
                knots = [WP[n('thumb_01_' + s)], base + ax * 0.05 * Lv, base + ax * 0.5 * Lv]
                tparam = lambda X: ((X - c0) @ ax - t_web) / Lv
                u_of = lambda t: np.where(t < 0.05, 0.6 + t * 4, np.where(t < 0.5, 1 + (t - 0.05) / 0.45, 2 + (t - 0.5) / 0.5))
            else:
                Lt_ = Lv * 1.3; t1 = t_web - 0.3 * Lv
                knots = [c0 + ax * t1, c0 + ax * (t1 + 0.43 * Lt_), c0 + ax * (t1 + 0.73 * Lt_)]
                tparam = lambda X: ((X - c0) @ ax - t1) / Lt_
                u_of = lambda t: np.where(t < 0.43, t / 0.43, np.where(t < 0.73, 1 + (t - 0.43) / 0.30, 2 + (t - 0.73) / 0.27))
            for k in range(3): newpos['%s_0%d_%s' % (f, k + 1, s)] = knots[k]
            code = FINGERS.index(f) if f != 'thumb' else 4
            lab[fi] = code; uu[fi] = u_of(tparam(Vf))
            if f != 'thumb':
                # dlaň u kořene prstu: plynulý přechod ruka -> článek 01
                rowv, colv = tr['rowv'], tr['colv']; web = sorted(tr['rows'])[0]
                x0, x1 = tr['rows'][web]; pad = (x1 - x0) * 0.25
                near = np.where((lab < 0) & (colv >= x0 - pad) & (colv <= x1 + pad) & (rowv < web) & (tparam(V) > -0.12))[0]
                lab[near] = code; uu[near] = np.minimum(u_of(tparam(V[near])), 0.0)
            stats.append('%s_%s %d' % (f, s, len(fi)))
            return True

        for f, tr in zip(FINGERS, fingers): chain(f, tr)
        if thumb is not None: chain('thumb', thumb)
        else:
            # palec leží v průmětu hřbetu přes dlaň: boční průmět (osa dlaně), bez vrcholů prstů
            for res in (0.0005, 0.0003):
                tr_ = [tr for tr in find_tracks((V - h) @ nrm, res, lab < 0)[:4]]
                if tr_:
                    best = min(tr_, key=lambda tr: np.linalg.norm(V[members(tr)].mean(0) - th) if members(tr).any() else 9)
                    if members(best).any() and np.linalg.norm(V[members(best)].mean(0) - th) < 0.06 and chain('thumb', best): break
        for i in np.where(lab >= 0)[0]:
            f = (FINGERS + ('thumb',))[lab[i]]; u = uu[i]
            bones = [hk] + [jn['%s_0%d_%s' % (f, k, s)] for k in (1, 2, 3)]
            w = np.zeros(4)      # ruka, 01, 02, 03; prolnutí kolem kloubů
            if u < -0.3: w[0] = 1
            elif u < 0.1: fr = (u + 0.3) / 0.4; w[0], w[1] = 1 - fr, fr
            elif u < 0.85: w[1] = 1
            elif u < 1.15: fr = (u - 0.85) / 0.3; w[1], w[2] = 1 - fr, fr
            elif u < 1.85: w[2] = 1
            elif u < 2.15: fr = (u - 1.85) / 0.3; w[2], w[3] = 1 - fr, fr
            else: w[3] = 1
            v = cand[i]; hw = D[v, hk]; D[v, hk] = 0
            for b, ww in zip(bones, w): D[v, b] += hw * ww
        if debug is not None: debug[s] = (cand, lab, uu, fax, lat)
    # vyhlazení vah ruky a prstů na svařené síti (bez ostrých skoků mezi články -> žádné trčící trojúhelníky)
    import scipy.sparse as sps
    hk_all = [k for nm, k in jn.items() if nm.split('_')[0] in ('hand',) + FINGERS + ('thumb',)]
    kq = np.round(P * 1e4).astype(np.int64); _, inv = np.unique(kq, axis=0, return_inverse=True); inv = inv.ravel()
    nw = inv.max() + 1; T = inv[I]
    r_ = np.concatenate([T[:, 0], T[:, 1], T[:, 2], T[:, 1], T[:, 2], T[:, 0]]); c_ = np.concatenate([T[:, 1], T[:, 2], T[:, 0], T[:, 0], T[:, 1], T[:, 2]])
    Aj = sps.csr_matrix((np.ones(len(r_)), (r_, c_)), shape=(nw, nw)); Aj.data[:] = 1
    Sm = sps.diags(1 / np.maximum(np.asarray(Aj.sum(1)).ravel(), 1)) @ Aj
    cnt = np.bincount(inv, minlength=nw)
    Dw = np.zeros((nw, nj)); np.add.at(Dw, inv, D); Dw /= cnt[:, None]
    fk = [k for k in hk_all if not j['nodes'][rig.joints[k]]['name'].startswith('hand')]
    mask = (Dw[:, hk_all].sum(1) > 0.98) & (Dw[:, fk].sum(1) > 0)
    mask = mask | (((Aj @ mask.astype(float)) > 0) & (Dw[:, hk_all].sum(1) > 0.98))
    for _ in range(3):
        Dn = Sm @ Dw; Dw[mask] = 0.5 * Dw[mask] + 0.5 * Dn[mask]
    D = Dw[inv]
    # posunout klouby (klidové rotace jsou nulové: lokální posun = rozdíl poloh)
    for nm in sorted(newpos, key=lambda nm: int(nm.split('_')[1])):
        i = n(nm); par = rig.par[i]
        ppos = newpos.get(j['nodes'][par]['name'], WP[par])
        j['nodes'][i]['translation'] = [float(x) for x in (newpos[nm] - ppos)]
        k = rig.joints.index(i)
        G = np.linalg.inv(IB[k].T); G[:3, 3] = newpos[nm]; IB[k] = np.linalg.inv(G).T
    g.write_acc(IBa, IB.reshape(-1, 16))
    top = np.argsort(-D, 1)[:, :4]
    Wn = np.take_along_axis(D, top, 1); Wn /= Wn.sum(1, keepdims=True)
    return top, Wn, ', '.join(stats)


# ------------------------------------------------------------------ pohyby
X, Y, Z = np.array([1.0, 0, 0]), np.array([0, 1.0, 0]), np.array([0, 0, 1.0])
FINGERS = ('index', 'middle', 'ring', 'pinky')


def smooth01(x):
    x = min(1.0, max(0.0, x)); return x * x * (3 - 2 * x)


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
        # klidová póza má nohy rozkročené (chodidla ~40 cm od sebe): úhel odklonu stehna od svislice
        self.splay = {}
        for s in 'lr':
            d = WP[n('foot_' + s)] - WP[n('thigh_' + s)]
            self.splay[s] = math.degrees(math.atan2(abs(d[0]), -d[1]))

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
        """abd = odklon nohy od svislice (stupně, kladně ven; záporně pod tělo); chodidlo zůstává rovně"""
        sgn = 1 if s == 'l' else -1
        a = sgn * (abd - self.splay[s])
        own['thigh_' + s] = qmul(qaxis(Z, a), qaxis(X, -hip))
        own['calf_' + s] = qaxis(X, knee)
        own['foot_' + s] = qmul(qaxis(Z, -a), qaxis(X, -ankle))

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
        # sevření kolem násady: pro každou ruku a nástroj prsty ohnuté přesně kolem válce násady
        self.wrap = {}
        for s in 'lr':
            for tool in grips:
                self.wrap[(s, tool)] = self.solve_wrap(s, HANDLE_R * grips[tool]['k'])

    def hand_mesh(self, s):
        """klidové vrcholy ruky (váha na ruce/prstech) a jejich převažující kost"""
        rig = self.rig; g = rig.g; j = g.j; n = rig.n
        if not hasattr(self, '_mesh'):
            prim = j['meshes'][0]['primitives'][0]
            P = g.acc(prim['attributes']['POSITION']).astype(float)
            Jn = g.acc(prim['attributes']['JOINTS_0']).astype(int); W = g.acc(prim['attributes']['WEIGHTS_0']).astype(float)
            node = np.array(j['skins'][0]['joints'])[Jn]
            self._mesh = (P, node, W)
        P, node, W = self._mesh
        top = node[np.arange(len(P)), W.argmax(1)]
        return P, top

    def solve_wrap(self, s, r):
        """úhly kloubů prstů tak, aby se články dotýkaly válce násady o poloměru r ležícího v dlani;
        vrací {'ang': {kost: stupně}, 'off': střed násady vůči kosti ruky (klid)}"""
        rig = self.rig; n = rig.n; WP = rig.WP
        u = self.ps.curl_axis[s] / np.linalg.norm(self.ps.curl_axis[s])
        h0 = WP[n('hand_' + s)]
        e1 = WP[n('middle_01_' + s)] - h0; e1 = e1 - u * (e1 @ u); e1 /= np.linalg.norm(e1)
        tip = WP[n('middle_03_' + s)] - WP[n('middle_01_' + s)]
        nrm = qrot(qaxis(u, 30), tip) - tip; nrm = nrm - u * (nrm @ u) - e1 * (nrm @ e1); nrm /= np.linalg.norm(nrm)
        P, top = self.hand_mesh(s)
        L = np.linalg.norm(WP[n('middle_01_' + s)] - h0)
        fing = [f for f in FINGERS if f != 'thumb']
        x_mcp = np.mean([(WP[n(f + '_01_' + s)] - h0) @ e1 for f in fing])
        # tloušťka dlaně (povrch dlaně nad kostí ruky) a prstů (vnitřní povrch nad kostí článku)
        pm = P[top == n('hand_' + s)] - h0
        pm = pm[((pm @ e1) > 0.45 * x_mcp) & ((pm @ e1) < 0.95 * x_mcp)]
        palm = float(np.percentile(pm @ nrm, 92)) if len(pm) > 20 else 0.2 * L
        tin = []
        for f in fing:
            b = n(f + '_02_' + s); v = P[top == b] - WP[b]
            if len(v) > 10: tin.append(np.percentile(v @ nrm, 90))
        t = min(float(np.median(tin)) if tin else 0.1 * L, 0.012 * L / 0.11)
        # násada leží napříč dlaní u kořenů prstů, prsty ji obtočí. Pracuje se přímo se sítí:
        # každý článek se ohne, dokud se jeho kůže nedotkne násady; poloha násady v dlani se hledá tak,
        # aby se jí dotýkala dlaň i prsty a nic se do ní nezařezávalo.
        mcp = np.mean([WP[n(f + '_01_' + s)] for f in fing], 0)
        e2 = np.cross(u, e1)
        def rot_about(V, piv, A):
            # V (m,3) otočené kolem osy u přes bod piv o úhly A (stupně) -> (len(A), m, 3)
            c = np.cos(np.radians(A))[:, None, None]; sn = np.sin(np.radians(A))[:, None, None]
            d = V - piv; du = (d @ u)[:, None] * u
            dp = d - du
            return piv + du + dp * c + np.cross(u, dp)[None] * sn
        segs = {f: [(WP[n('%s_0%d_%s' % (f, k, s))].copy(), P[top == n('%s_0%d_%s' % (f, k, s))].copy()) for k in (1, 2, 3)] for f in fing}
        palmV = P[top == n('hand_' + s)]
        palmV = palmV[((palmV - h0) @ e1) > 0.3 * x_mcp]
        LIM = ((-10.0, 95.0), (0.0, 105.0), (0.0, 85.0))
        MINB = (15.0, 30.0, 20.0)
        A = {k: np.arange(LIM[k][0], LIM[k][1] + 0.1, 2.0) for k in range(3)}
        # konce článků (vzdálenější 35 % vrcholů podél článku) – ty mají na násadu dosednout
        far = {}
        for f in fing:
            pv = [sg[0] for sg in segs[f]]; vs = [sg[1] for sg in segs[f]]
            for k in range(3):
                if len(vs[k]) == 0: far[(f, k)] = np.zeros(0, bool); continue
                dk = (pv[k + 1] - pv[k]) if k < 2 else (vs[k].mean(0) - pv[k])
                pr = (vs[k] - pv[k]) @ dk
                far[(f, k)] = pr >= np.percentile(pr, 65)
        def wrap_at(C):
            def dist(X):
                d = X - C; d = d - (d @ u)[..., None] * u
                return np.linalg.norm(d, axis=-1)
            ang = {}; allV = []; miss = 0.0
            for f in fing:
                pv = [sg[0].copy() for sg in segs[f]]; vs = [sg[1].copy() for sg in segs[f]]
                for k in range(3):
                    if len(vs[k]) == 0: ang['%s_0%d_%s' % (f, k + 1, s)] = MINB[k]; continue
                    R3 = rot_about(vs[k], pv[k], A[k]); dk = dist(R3)       # (a, m)
                    end = np.percentile(dk[:, far[(f, k)]], 10, axis=1)    # konec článku u násady
                    cut = np.percentile(dk, 2, axis=1)                     # zářez do násady
                    hit = np.nonzero((end <= r + 0.0015) | (cut < r - 0.003))[0]
                    if len(hit): a = float(A[k][hit[0]])
                    else: a = float(A[k][-1]); miss += float(end[-1] - r)
                    a = max(a, MINB[k])
                    for m in range(k, 3):
                        vs[m] = rot_about(vs[m], pv[k], np.array([a]))[0]
                        if m > k: pv[m] = rot_about(pv[m][None], pv[k], np.array([a]))[0, 0]
                    ang['%s_0%d_%s' % (f, k + 1, s)] = a
                allV.append(np.concatenate(vs))
            V = np.concatenate(allV); dv = dist(V); dp = dist(palmV)
            pen = max(0.0, (r - 0.004) - min(np.percentile(dv, 1), np.percentile(dp, 1)))
            gap = max(0.0, np.percentile(dp, 3) - (r + 0.002))       # dlaň se má násady dotýkat
            return gap + miss + 8 * pen, ang, float(min(dv.min(), dp.min()))
        C0 = mcp - e1 * (0.3 * r) + nrm * (t + r)
        best = None
        for step, span in ((0.004, 0.016), (0.001, 0.004)):
            c0 = C0 if best is None else best[3]
            for x in np.arange(-span, span + 1e-9, step):
                for y in np.arange(-span, span + 1e-9, step):
                    C = c0 + e1 * x + e2 * y
                    c_, ang_, hole = wrap_at(C)
                    c_ += 0.15 * np.linalg.norm(C - C0)                # drž násadu u kořenů prstů
                    if best is None or c_ < best[0]: best = (c_, ang_, hole, C)
        _, ang, hole, C = best
        us = [(WP[n(f + '_01_' + s)] - C) @ u for f in fing]
        return {'ang': ang, 'off': C + u * float(np.mean(us)) - h0, 'r': r, 'hole': hole, 'palm': palm, 't': t}

    def grip_fingers(self, own, s, tool):
        """prsty sevřené kolem násady nástroje, palec přes ně"""
        a = self.ps.curl_axis[s]; w = self.wrap[(s, tool)]
        for b, deg in w['ang'].items(): own[b] = qaxis(a, deg)
        rig = self.rig
        hand = rig.WP[rig.n('hand_' + s)]; mid = rig.WP[rig.n('middle_01_' + s)]
        own['thumb_01_' + s] = qaxis(mid - hand, 30 if s == 'r' else -30)
        own['thumb_02_' + s] = qaxis(a, 30)
        own['thumb_03_' + s] = qaxis(a, 35)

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
            # došlap blízko osy těla (stopa ~10–15 cm), švihová noha jde rovně pod kyčlí
            ps.legs(own, s, hip, knee, ankle, abd=-1.5 if not run else -2.5)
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

    # ---------------- chůze s chodidly na zemi (IK nohou)
    # Stojná noha stojí pevně (v rámci postavy jede dozadu přesně rychlostí chůze → v enginu neklouže),
    # došlap na patu, odval přes celé chodidlo, odraz ze špičky (prsty zůstávají na zemi), švih s ohnutým
    # kolenem. Pánev: výška z dosahu nohou (pohupování ~3 cm), přenos váhy do strany, natočení s krokem.
    STANCE = 0.62

    def walk_setup(self, period):
        rig = self.rig; n = rig.n; WP = rig.WP; ps = self.ps; H = self.height
        u = H / 2.04                                     # model ~2.04 jednotek na 1,8 m
        S = 0.60 * H * period                            # délka dvojkroku: hra jede 0,60 výšky postavy za sekundu
        st = {'S': S, 'u': u, 'z0': 0.33 * S}
        for sd in 'lr':
            sg = 1 if sd == 'l' else -1
            A0 = WP[n('foot_' + sd)].copy(); B0 = WP[n('ball_' + sd)].copy(); He = ps.heel[sd].copy()
            st[sd] = {'A0': A0, 'B0': B0, 'He': He, 'x': sg * 0.075 * u, 'out': sg * 6.0,
                      'L1': np.linalg.norm(WP[n('calf_' + sd)] - WP[n('thigh_' + sd)]),
                      'L2': np.linalg.norm(WP[n('foot_' + sd)] - WP[n('calf_' + sd)])}
        return st

    def foot_at(self, st, sd, p):
        """poloha kotníku a natočení chodidla (D chodidla, D prstů) pro fázi kroku p (0 = došlap patou)"""
        c = st[sd]; S = st['S']; ST = self.STANCE
        Rout = qaxis(Y, c['out'])
        def place(z, pitch, pivot):
            flat = lambda v: np.array([c['x'], c['A0'][1], z]) + qrot(Rout, v - c['A0'])
            Q = qmul(qmul(Rout, qaxis(X, pitch)), qinv(Rout))
            C = flat(pivot)
            ank = C + qrot(Q, flat(c['A0']) - C)
            return ank, qmul(Q, Rout)
        def stance(p):
            z = st['z0'] - S * p
            if p < 0.1:
                k = smooth01(p / 0.1); ank, Df = place(z, -14.0 * (1 - k), c['He']); return ank, Df, Df
            if p < 0.40:
                ank, Df = place(z, 0.0, c['A0']); return ank, Df, Df
            k = smooth01((p - 0.40) / (ST - 0.40))
            ank, Df = place(z, 34.0 * k, c['B0']); return ank, Df, Rout
        if p < ST: return stance(p)
        q = (p - ST) / (1 - ST)
        a0, _, _ = stance(ST - 1e-6); a1, _, _ = stance(0.0)
        m = smooth01(q)
        ank = a0 + (a1 - a0) * m
        ank[1] += 0.085 * st['u'] * math.sin(math.pi * min(1.0, q * 1.12)) ** 1.2
        pitch = 34.0 + (-14.0 - 34.0) * smooth01(min(1.0, q * 1.1))
        _, Df = place(0.0, pitch, c['A0'])
        return ank, Df, Df

    def gait_ik(self, ph, period, carry=False, hold=False, barrow=False):
        """chůze: own (pánev, páteř, paže) + override nohou + posun pánve"""
        key = round(period, 4)
        if not hasattr(self, '_wst'): self._wst = {}
        if key not in self._wst: self._wst[key] = self.walk_setup(period)
        st = self._wst[key]; rig = self.rig; n = rig.n; ps = self.ps; u = st['u']
        own, _ = self.gait(ph, carry=carry, hold=hold)
        for sd in 'lr':
            for b in ('thigh_', 'calf_', 'foot_', 'ball_'): own.pop(b + sd, None)
        c2 = math.cos(2 * math.pi * ph)
        own['pelvis'] = self.pelvis_rot(ph)
        own['spine_01'] = qmul(qaxis(X, 6.0 if barrow else (2.0 if not carry else 4.0)), qaxis(Y, (1.0 if barrow else 3.0) * c2))
        own['spine_02'] = qmul(qaxis(X, 3.0 if barrow else 0.0), qaxis(Y, (1.0 if barrow else 2.5) * c2))
        own['spine_03'] = qmul(qaxis(X, 1.5), qaxis(Y, 1.5 * c2))
        own['neck_01'] = qmul(qaxis(Y, -0.8 * c2), qaxis(X, -3.0))
        feet = {sd: self.foot_at(st, sd, (ph + (0.0 if sd == 'l' else 0.5)) % 1.0) for sd in 'lr'}
        side = 0.022 * u * math.cos(2 * math.pi * (ph - 0.31))      # přenos váhy nad stojnou nohu
        H = self.pelvis_height(st, ph, own, feet, side)
        pel = np.array([side, H, 0.0])
        R, T, D, P = rig.pose(own, None, pel)
        ov = {}
        for sd in 'lr':
            ank, Df, Db = feet[sd]
            hip = P[n('thigh_' + sd)]; c = st[sd]
            pole = hip + np.array([0.0, -0.5, 1.0]) * u + np.array([c['x'] * 0.6, 0, 0])
            knee = ik2(hip, ank, c['L1'], c['L2'], pole)
            r1 = rig.WP[n('calf_' + sd)] - rig.WP[n('thigh_' + sd)]; r2 = rig.WP[n('foot_' + sd)] - rig.WP[n('calf_' + sd)]
            Dt = qbetween(r1, knee - hip)
            Dc = qmul(qbetween(qrot(Dt, r2), ank - knee), Dt)
            ov['thigh_' + sd] = Dt; ov['calf_' + sd] = Dc; ov['foot_' + sd] = Df; ov['ball_' + sd] = Db
        return own, ov, pel

    @staticmethod
    def pelvis_rot(ph):
        """pánev se natáčí s krokem (kyčel vykračující nohy dopředu) a na straně švihové nohy mírně klesá"""
        return qmul(qaxis(Y, -4.0 * math.cos(2 * math.pi * ph)), qaxis(Z, 2.0 * math.sin(2 * math.pi * (ph - 0.06))))

    def pelvis_height(self, st, ph, own, feet, side):
        """výška pánve: co nejvýš, aby obě nohy dosáhly (s rezervou), s plynulým pohupováním"""
        if not hasattr(self, '_ph_cache'): self._ph_cache = {}
        key = (round(st['S'], 5), id(st))
        if key not in self._ph_cache:
            N = 64; rig = self.rig; n = rig.n; hmax = np.zeros(N)
            for i in range(N):
                f = i / N
                ft = {sd: self.foot_at(st, sd, (f + (0.0 if sd == 'l' else 0.5)) % 1.0) for sd in 'lr'}
                sd_ = 0.022 * st['u'] * math.cos(2 * math.pi * (f - 0.31))
                o2 = dict(own); o2['pelvis'] = self.pelvis_rot(f)
                _, _, _, P0 = rig.pose(o2, None, np.array([sd_, 0.0, 0.0]))
                best = 1e9
                for sd in 'lr':
                    hip = P0[n('thigh_' + sd)]; a = ft[sd][0]; L = (st[sd]['L1'] + st[sd]['L2']) * 0.997
                    dx, dz = a[0] - hip[0], a[2] - hip[2]
                    best = min(best, a[1] - hip[1] + math.sqrt(max(0.0, L * L - dx * dx - dz * dz)))
                hmax[i] = best
            cap = hmax.min() + 0.055 * st["u"]
            h = np.minimum(hmax, cap)
            for _ in range(6): h = np.minimum((np.roll(h, 1) + 2 * h + np.roll(h, -1)) / 4, hmax)
            self._ph_cache[key] = h
        h = self._ph_cache[key]; N = len(h)
        x = ph * N; i = int(math.floor(x)) % N; f = x - math.floor(x)
        return h[i] * (1 - f) + h[(i + 1) % N] * f

    def walk(self, t, period, **kw):
        own, ov, pel = self.gait_ik(t / period % 1.0, period, **kw)
        return self.rig.pose(own, ov, pel)

    # ---------------- kolečko: obě ruce na rukojetích, pevně před tělem (kolečko jede s postavou)
    def barrow_spec(self):
        """cíle rukou (jednotky postavy, kořen): bok = rozteč rukojetí, dopředu 30 cm, výška tak, aby paže
        v předklonu tlačení byly skoro natažené (jako u skutečného kolečka – nese se na natažených pažích)"""
        if hasattr(self, '_bspec'): return self._bspec
        rig = self.rig; n = rig.n
        m2u = self.mesh_h / self.char_fit
        side, fwd = BARROW_SIDE_M * m2u, BARROW_FWD_M * m2u
        own, ov, pel = self.gait_ik(0.0, 1.08, barrow=True)
        _, _, _, P = rig.pose(own, ov, pel)
        ups = []
        for s_, sg in (('l', 1), ('r', -1)):
            sh = P[n('upperarm_' + s_)]
            L = (self.l_ua[s_] + self.l_la[s_]) * 0.93 + np.linalg.norm(self.wrap[(s_, 'barrow')]['off'])
            dx, dz = sg * side - sh[0], fwd - sh[2]
            ups.append(sh[1] - math.sqrt(max(0.0, L * L - dx * dx - dz * dz)))
        up = max(ups)
        self._bspec = {'side': side, 'fwd': fwd, 'up': up,
                       'frac': {'side': side / self.mesh_h, 'fwd': fwd / self.mesh_h, 'up': up / self.mesh_h}}
        return self._bspec

    def barrow_arms(self, own, ov, pel):
        rig = self.rig; n = rig.n; sp = self.barrow_spec()
        for s_ in 'lr': self.grip_fingers(own, s_, 'barrow')
        _, _, _, P = rig.pose(own, ov, pel)
        axis = np.array([0.0, -0.25, 1.0])       # rukojeť míří dopředu a mírně dolů
        for s_, sg in (('l', 1), ('r', -1)):
            tgt = np.array([sg * sp['side'], sp['up'], sp['fwd']])
            sh = P[n('upperarm_' + s_)]
            pole = sh + np.array([sg * 0.35, -0.25, -0.6]) * self.height * 0.5
            ov = self.solve_arm(s_, P, ov, tgt, pole, grip_axis=axis, tool='barrow')
        return rig.pose(own, ov, pel)

    def barrow(self, t, period=None):
        """period = None: stojí s kolečkem v rukou, jinak tlačí kolečko (chůze)"""
        if period:
            own, ov, pel = self.gait_ik(t / period % 1.0, period, barrow=True)
            return self.barrow_arms(own, ov, pel)
        own = self.base({}, t)
        sway = math.sin(2 * math.pi * t / 8.0)
        ps = self.ps
        ps.legs(own, 'l', 4 + 1.0 * sway, 8, -4, abd=2.0)
        ps.legs(own, 'r', 4 - 1.0 * sway, 8, -4, abd=2.0)
        own['spine_01'] = qaxis(X, 6.0); own['spine_02'] = qaxis(X, 3.0); own['neck_01'] = qaxis(X, -6.0)
        R, T, D, P = self.rig.pose(own, None, np.zeros(3))
        dy = self.ps.ground(D, P)
        pel = np.array([0.0, dy, 0.0])
        return self.barrow_arms(own, {}, pel)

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

    def grip_hand(self, s, D_la, axis):
        """natočení ruky: linie ukazováček–malíček (otvor pěsti) podél osy násady, co nejmenší ohyb zápěstí"""
        a = qrot(D_la, self.ps.curl_axis[s])
        u = axis / np.linalg.norm(axis)
        if a @ u < 0: u = -u
        return qmul(qbetween(a, u), D_la)

    def spread_twist(self, s, D_ua, D_la, hand_D, share=0.6):
        """kroucení zápěstí kolem osy předloktí převezme z části předloktí (jinak se zápěstí „škrtí“)"""
        rig = self.rig; n = rig.n
        w = qrot(D_la, rig.WP[n('hand_' + s)] - rig.WP[n('lowerarm_' + s)]); w = w / np.linalg.norm(w)
        q = qmul(hand_D, qinv(D_la))
        proj = (q[:3] @ w) * w
        tw = np.array([proj[0], proj[1], proj[2], q[3]]); nn = np.linalg.norm(tw)
        if nn < 1e-6: return D_la
        tw /= nn
        ang = 2 * math.atan2(np.linalg.norm(tw[:3]), tw[3])
        if ang > math.pi: ang -= 2 * math.pi
        axis = tw[:3] / (np.linalg.norm(tw[:3]) + 1e-12)
        return qmul(qaxis(axis, math.degrees(ang * share)), D_la)

    def solve_arm(self, s, P, ov, target, pole, hand_D=None, palm=False, grip_axis=None, tool='scythe'):
        """IK paže: handslot (pravá) / dlaň (palm) / střed pěsti (grip_axis) / zápěstí do cíle; ov = override D"""
        rig = self.rig; n = rig.n
        ua, la, ha = n('upperarm_' + s), n('lowerarm_' + s), n('hand_' + s)
        root = P[ua]
        if grip_axis is not None:
            off = self.wrap[(s, tool)]['off']; r_ua = rig.WP[la] - rig.WP[ua]; r_la = rig.WP[ha] - rig.WP[la]
            hD = np.array([0, 0, 0, 1.0]); wrist = target - off
            for _ in range(6):
                elbow = ik2(root, wrist, self.l_ua[s], self.l_la[s], pole)
                D_ua = qbetween(r_ua, elbow - root)
                D_la = qmul(qbetween(qrot(D_ua, r_la), wrist - elbow), D_ua)
                hD = self.grip_hand(s, D_la, grip_axis)
                wrist = target - qrot(hD, off)
            ov['upperarm_' + s] = D_ua
            ov['lowerarm_' + s] = self.spread_twist(s, D_ua, D_la, hD)
            ov['hand_' + s] = hD
            return ov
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
        if hand_D is not None:
            ov['hand_' + s] = hand_D
            ov['lowerarm_' + s] = self.spread_twist(s, D_ua, D_la, hand_D)
        return ov

    def hold_target(self, P):
        n = self.rig.n; H = self.height
        ua = P[n('upperarm_r')]
        return np.array([ua[0] * 1.2, 0.52 * H, P[n('pelvis')][2] + 0.22 * H / 2.04])

    def hold_pose(self, own, tool):
        """pravá ruka drží nástroj svisle u boku (předpočítané rotace paže z make_grips)"""
        for k, v in self.hold_own.items(): own[k] = v
        self.grip_fingers(own, 'r', tool)

    def hold(self, t, tool):
        own = self.base({}, t)
        self.hold_pose(own, tool)
        sway = math.sin(2 * math.pi * t / 8.0)
        own['pelvis'] = qaxis(Z, 1.0 * sway)
        ps = self.ps
        ps.legs(own, 'l', 2, 4, -2, abd=2.0); ps.legs(own, 'r', 2, 4, -2, abd=2.0)
        return self.finish(own)

    def hold_walk(self, t, period, tool):
        own, ov, pel = self.gait_ik(t / period % 1.0, period, hold=True)
        self.hold_pose(own, tool)
        return self.rig.pose(own, ov, pel)

    def frame_tool(self, up_dir, side_dir, tool):
        """natočení nástroje: model +Y (nebo -Y u vidlí) = up_dir, model -X = side_dir"""
        cfg = TOOLCFG[tool]
        ty = up_dir / np.linalg.norm(up_dir) * cfg['work_sign']
        tx = -side_dir; tx = tx - ty * (tx @ ty); tx /= np.linalg.norm(tx)
        return mat2q(np.stack([tx, ty, np.cross(tx, ty)], 1))

    def mow_state(self, ph):
        if ph < 0.62: return -1 + 2 * (0.5 - 0.5 * math.cos(math.pi * ph / 0.62))
        return 1 - 2 * (0.5 - 0.5 * math.cos(math.pi * (ph - 0.62) / 0.38))

    def mow_body(self, s, tool='scythe'):
        ps = self.ps; own = {}
        twist = 34 * s
        # relativně vzpřímený postoj, uvolněná ramena (dolní rukojeť ve výšce kyčle)
        own['pelvis'] = qmul(qaxis(Y, twist * 0.35), qaxis(X, 4))
        own['spine_01'] = qmul(qaxis(Y, twist * 0.25), qaxis(X, 8))
        own['spine_02'] = qmul(qaxis(Y, twist * 0.2), qaxis(X, 6))
        own['spine_03'] = qmul(qaxis(Y, twist * 0.15), qaxis(X, 2))
        own['neck_01'] = qmul(qaxis(Y, -twist * 0.45), qaxis(X, -6))
        step = 0.5 + 0.5 * s
        ps.legs(own, 'l', 16 + 4 * step, 26, -8, abd=9)
        ps.legs(own, 'r', 2 - 4 * step, 22, -10, abd=2)
        self.grip_fingers(own, 'r', tool); self.grip_fingers(own, 'l', tool)
        return own

    def mow_tool(self, P, s, tool='scythe', dyaw=0.0, de=0.0):
        """poloha úchopu (pravá ruka) a natočení kosy pro fázi švihu s ∈ [-1, 1]"""
        n = self.rig.n; H = self.height; k = self.grips[tool]['k']; cfg = TOOLCFG[tool]
        yaw = math.radians(50 * s - 12)
        fwd = np.array([math.sin(yaw), 0, math.cos(yaw)]); left = np.array([math.cos(yaw), 0, -math.sin(yaw)])
        pel = P[n('pelvis')]
        h = 0.50 * H
        grip = np.array([pel[0], h, pel[2]]) + fwd * 0.46 * H / 2.04 - left * 0.16 * H / 2.04
        sh = P[n('upperarm_r')]; reach = (self.l_ua['r'] + self.l_la['r']) * 0.97 + 0.10 * H / 2.04
        d = grip - sh
        if np.linalg.norm(d) > reach: grip = sh + d / np.linalg.norm(d) * reach
        h = grip[1]
        reach = (BLADE_END - cfg['work_grip'][1]) * k
        tip_h = 0.012 * H / 1.8                   # ostří ~1 cm nad zemí
        e = math.asin(max(-0.95, min(0.95, (h - tip_h) / reach))) + math.radians(de)
        az = yaw - math.radians(40) + math.radians(dyaw)
        down = np.array([math.sin(az) * math.cos(e), -math.sin(e), math.cos(az) * math.cos(e)])
        side = np.array([math.cos(az), 0, -math.sin(az)])
        return grip, self.frame_tool(down, side, tool)

    def blade_verts(self, tool='scythe'):
        """vrcholy čepele kosy (souřadnice nástroje), řídce – pro hlídání výšky ostří nad zemí"""
        if getattr(self, '_blade', None) is None:
            tg = GLB(os.path.join(TOOLS, tool + '.glb'))
            V = np.concatenate([tg.acc(pr['attributes']['POSITION']).astype(float)
                                for m in tg.j['meshes'] for pr in m['primitives']])
            V = V[V[:, 1] > 0.6]
            self._blade = V[::max(1, len(V) // 400)]
        return self._blade

    def mow_offsets(self, ph, period, tool='scythe', N=32):
        """natočení kosy (yaw, sklon) pro fázi švihu. Nejlepší plynulá dráha přes celý cyklus
        (dynamické programování: cena pózy + cena za změnu mezi snímky), aby kosa necukala
        a nepřeskakovala mezi dvěma řešeními."""
        tab = getattr(self, '_mow_tab', {}).get(tool)
        if tab is None:
            C = np.array([self.mow(i / N * period, period, tool, search_only=True) for i in range(N)])
            St = np.array(MOW_STATES, float)
            d = St[:, None, :] - St[None, :, :]
            trans = 0.6 * ((d[..., 0] / 4) ** 2 + (d[..., 1] / 3) ** 2)
            M = 3 * N                                   # cyklus třikrát za sebou, bere se prostřední
            acc = C[0].copy(); back = []
            for i in range(1, M):
                tot = acc[:, None] + trans
                arg = tot.argmin(0); back.append(arg)
                acc = tot[arg, np.arange(len(St))] + C[i % N]
            path = [int(acc.argmin())]
            for arg in reversed(back): path.append(int(arg[path[-1]]))
            path = path[::-1][N:2 * N]
            tab = St[path]
            for _ in range(2):
                tab = (np.roll(tab, 1, 0) + 2 * tab + np.roll(tab, -1, 0)) / 4
            self._mow_tab = getattr(self, '_mow_tab', {}); self._mow_tab[tool] = tab
        x = ph * N; i = int(math.floor(x)) % N; f = x - math.floor(x)
        return tab[i] * (1 - f) + tab[(i + 1) % N] * f

    def mow(self, t, period, tool='scythe', search_only=False):
        """sečení: trup se otáčí zprava doleva, ostří těsně nad zemí, pravá ruka na prostřední rukojeti, levá na horní"""
        rig = self.rig; n = rig.n
        s = self.mow_state(t / period % 1.0)
        own = self.mow_body(s, tool)
        R, T, D, P = self.finish(own)
        # natočení kosy kolem pravé ruky tak, aby levá ruka dosáhla na horní rukojeť, ta zůstala před
        # trupem (ne v košili) a ostří šlo těsně nad zemí
        k = self.grips[tool]['k']; off_l = self.wrap[('l', tool)]['off']; cfg = TOOLCFG[tool]
        pole_l = P[n('upperarm_l')] + np.array([0.6, -0.3, 0.2])
        sp = n('spine_02'); fwd_b = qrot(D[sp], np.array([0, 0, 1.0])); clear = 0.32 * self.height / 2.04
        BV = self.blade_verts(tool)
        def end_h(gr, R_): return (gr + qrot(R_, (np.array([cfg['work_grip'][0], BLADE_END, 0]) - cfg['work_grip']) * k))[1]
        grip0, Rt0 = self.mow_tool(P, s, tool); h0 = end_h(grip0, Rt0)
        def cost_of(gr, R_, dy, de):
            top = gr + qrot(R_, (cfg['work_left'] - cfg['work_grip']) * k)
            front = (top - P[sp]) @ fwd_b
            low = float((gr[1] + qrot(np.broadcast_to(R_, (len(BV), 4)), (BV - cfg['work_grip']) * k)[:, 1]).min())
            c = (max(0.0, clear - front) * 100 + abs(end_h(gr, R_) - h0) * 30 + abs(dy) * 0.01 + abs(de) * 0.015
                 + max(0.0, 0.004 * self.height / 1.8 - low) * 400 + max(0.0, low - 0.03 * self.height / 1.8) * 40)
            if c > 50: return c
            ov = self.solve_arm('l', P, {}, top, pole_l, grip_axis=qrot(R_, cfg['left_axis']), tool=tool)
            R2, T2, D2, P2 = self.finish(own, ov)
            h = n('hand_l')
            return c + np.linalg.norm(P2[h] + qrot(D2[h], off_l) - top) * 100
        if search_only:
            return np.array([cost_of(*self.mow_tool(P, s, tool, dy, de), dy, de) for dy, de in MOW_STATES])
        dy, de = self.mow_offsets(t / period % 1.0, period, tool)
        grip, Rt = self.mow_tool(P, s, tool, dy, de)
        slot, Rs = self.slot_for(grip, Rt, tool, 'work')
        ov = {}
        self.solve_arm('r', P, ov, slot, P[n('upperarm_r')] + np.array([-0.5, -0.3, -0.2]), self.hand_for_tool(Rt, tool, 'work'))
        top = grip + qrot(Rt, (TOOLCFG[tool]['work_left'] - TOOLCFG[tool]['work_grip']) * self.grips[tool]['k'])
        self.solve_arm('l', P, ov, top, P[n('upperarm_l')] + np.array([0.6, -0.3, 0.2]), grip_axis=qrot(Rt, TOOLCFG[tool]['left_axis']), tool=tool)
        return self.finish(own, ov)

    def fork_state(self, ph):
        return bump(ph, 0.25, 0.12), bump(ph, 0.62, 0.11)

    def fork_body(self, dip, lift, tool='pitchfork'):
        ps = self.ps; own = {}
        own['spine_01'] = qmul(qaxis(X, 14 + 18 * dip - 8 * lift), qaxis(Y, 22 * lift - 10))
        own['spine_02'] = qmul(qaxis(X, 8 + 10 * dip), qaxis(Y, 10 * lift - 5))
        own['neck_01'] = qaxis(X, -10 - 14 * dip)
        ps.legs(own, 'l', 22 + 12 * dip, 22 + 30 * dip, -10 - 6 * dip, abd=8)
        ps.legs(own, 'r', 4 + 10 * dip, 16 + 30 * dip, -12 - 6 * dip, abd=2)
        self.grip_fingers(own, 'r', tool); self.grip_fingers(own, 'l', tool)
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
        own = self.fork_body(dip, lift, tool)
        R, T, D, P = self.finish(own)
        grip, Rt = self.fork_tool(P, dip, lift, tool)
        slot, Rs = self.slot_for(grip, Rt, tool, 'work')
        ov = {}
        self.solve_arm('r', P, ov, slot, P[n('upperarm_r')] + np.array([-0.5, -0.3, -0.3]), self.hand_for_tool(Rt, tool, 'work'))
        other = grip + qrot(Rt, (TOOLCFG[tool]['work_left'] - TOOLCFG[tool]['work_grip']) * self.grips[tool]['k'])
        self.solve_arm('l', P, ov, other, P[n('upperarm_l')] + np.array([0.5, -0.5, -0.1]), grip_axis=qrot(Rt, TOOLCFG[tool]['left_axis']), tool=tool)
        return self.finish(own, ov)


# ------------------------------------------------------------------ úchop (GRIP)
# hold = nesení (pěst kolem násady, nástroj svisle), work = práce (kosa: prostřední rukojeť, vidle: konec násady)
TOOLCFG = {
    # *_axis = směr násady v místě úchopu (souřadnice modelu nástroje): pěst ji obepíná
    # kosa: při nesení pěst kolem kosiště nad dolní rukojetí (konec kosiště na zemi); při sečení pravá ruka na dolní rukojeti
    # (kolík ve výšce kyčle), levá na horní rukojeti (o předloktí dál) – obě rukojeti míří +X
    'scythe': {'len': 1.90, 'hold_up': +1, 'hold_grip': np.array([0.31, 0.25, 0.0]), 'work_sign': +1,
               'work_grip': np.array([0.465, -0.005, 0.0]), 'work_left': np.array([0.465, -0.485, 0.0]),
               'hold_axis': Y, 'work_axis': X, 'left_axis': X},
    'pitchfork': {'len': 1.50, 'hold_up': -1, 'hold_grip': np.array([0.0, 0.0, -0.077]), 'work_sign': -1,
                  'work_grip': np.array([0.0, 0.80, -0.077]), 'work_left': np.array([0.0, 0.54, -0.077]),
                  'hold_axis': Y, 'work_axis': Y, 'left_axis': Y},
}


SNATH_VERSION = 1
MOW_STATES = [(dy, de) for dy in range(-60, 21, 4) for de in range(-12, 13, 3)]   # natočení kosy (yaw, sklon)
SNATH_END = -0.575                                     # horní konec kosiště po úpravě (jednotky modelu kosy)
SNATH_STRETCH = 1.33
BLADE_END = 0.951 + 0.64 * (SNATH_STRETCH - 1)          # konec u čepele


def shorten_snath():
    """kosiště podle skutečné kosy: dolní rukojeť ve výšce kyčle a čepel na zemi (spodní úsek kosiště
    prodloužen o 1/3), horní rukojeť ~48 cm nad dolní („aspoň na délku předloktí“, původně ~85 cm).
    Rukojeti a čepel se jen posouvají, tvar se nemění."""
    path = os.path.join(TOOLS, 'scythe.glb'); g = GLB(path)
    ex = g.j.setdefault('asset', {}).setdefault('extras', {})
    if ex.get('lef_snath') == SNATH_VERSION: return
    prim = g.j['meshes'][0]['primitives'][0]; ia = prim['attributes']['POSITION']
    P = g.acc(ia).astype(float); y = P[:, 1].copy()
    # spodní úsek (mezi dolní rukojetí a čepelí) natáhnout, čepel posunout
    m = (y >= 0.06) & (y < 0.70); P[m, 1] = 0.06 + (y[m] - 0.06) * SNATH_STRETCH
    m = y >= 0.70; P[m, 1] = y[m] + 0.64 * (SNATH_STRETCH - 1)
    # horní úsek zkrátit, horní rukojeť s koncem posunout
    m = (y < -0.30) & (y >= -0.775); P[m, 1] = -0.30 + (y[m] + 0.30) * (0.10 / 0.475)
    m = y < -0.775; P[m, 1] = y[m] + 0.375
    g.write_acc(ia, P.astype(np.float32))
    a = g.j['accessors'][ia]; a['min'] = [float(v) for v in P.min(0)]; a['max'] = [float(v) for v in P.max(0)]
    ex['lef_snath'] = SNATH_VERSION
    g.save(path)
    print('kosiště upraveno')


def height_mesh(rig):
    """výška modelu (nejvyšší vrchol) – to je výška, na kterou hra model zmenší (spawn fit)"""
    g = rig.g; prim = g.j['meshes'][0]['primitives'][0]
    return float(g.acc(prim['attributes']['POSITION'])[:, 1].max())


def make_grips(rig, char_fit):
    """úchopy pro nástroje: q (natočení vůči handslot.r), p (posun, jednotky postavy), k (měřítko modelu nástroje)"""
    height = rig.WP[rig.n('head')][1] / 0.9
    s_c = char_fit / height
    grips = {t: {'k': c['len'] / s_c / TOOL_RAW,
                 'hold': {'q': np.array([0, 0, 0, 1.0]), 'p': np.zeros(3)},
                 'work': {'q': np.array([0, 0, 0, 1.0]), 'p': np.zeros(3)}} for t, c in TOOLCFG.items()}
    clips = Clips(rig, grips)
    clips.char_fit = char_fit
    clips.mesh_h = height_mesh(rig)
    for s_ in 'lr':
        clips.wrap[(s_, 'barrow')] = clips.solve_wrap(s_, BARROW_R_M * clips.mesh_h / char_fit)
    n = rig.n
    # --- nesení: IK pravé paže k bodu vedle nohy, ruka pokračuje předloktím
    own = clips.base({}, 0.0, breath=False)
    R, T, D, P = rig.pose(own)
    target = clips.hold_target(P)
    ov = clips.solve_arm('r', P, {}, target, P[n('upperarm_r')] + np.array([-0.4, -0.3, -0.5]), grip_axis=Y)
    clips.grip_fingers(own, 'r', 'scythe')
    R, T, D, P = rig.pose(own, ov)
    par = lambda nm: D[rig.par[n(nm)]]
    clips.hold_own = {'upperarm_r': qmul(qinv(par('upperarm_r')), ov['upperarm_r']),
                      'lowerarm_r': qmul(qinv(ov['upperarm_r']), ov['lowerarm_r']),
                      'hand_r': qmul(qinv(ov['lowerarm_r']), ov['hand_r'])}
    hs = n('handslot.r'); Rs = qmul(D[hs], rig.WR[hs])
    for tool, c in TOOLCFG.items():
        k = grips[tool]['k']
        # kosa: rukojeti míří dopředu (ne do stehna), ostří dozadu
        Rt = qaxis(Y, -90) if c['hold_up'] > 0 else qaxis(Z, 180)
        gp = c['hold_grip'].copy()
        if not c.get('hold_fixed'):
            bottom = SNATH_END if c['hold_up'] > 0 else 0.95
            gp[1] = bottom + c['hold_up'] * (target[1] - 0.01) / k
            gp[1] = max(-0.85, min(0.85, gp[1]))
        c['hold_grip'] = gp
        O = target - qrot(Rt, gp * k)
        grips[tool]['hold'] = {'q': qmul(qinv(Rs), Rt), 'p': qrot(qinv(Rs), O - P[hs])}
    # --- práce: úchop ze střední fáze pohybu, ruka pokračuje předloktím
    for tool, fn in (('scythe', 'mow'), ('pitchfork', 'fork')):
        if fn == 'mow':
            own = clips.mow_body(0.0); R, T, D, P = clips.finish(own); grip, Rt = clips.mow_tool(P, 0.0, tool)
        else:
            own = clips.fork_body(0.5, 0.0); R, T, D, P = clips.finish(own); grip, Rt = clips.fork_tool(P, 0.5, 0.0, tool)
        ov = clips.solve_arm('r', P, {}, grip, P[n('upperarm_r')] + np.array([-0.5, -0.3, -0.2]), grip_axis=qrot(Rt, TOOLCFG[tool]['work_axis']), tool=tool)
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
    ('Farm_Barrow', 8.0, 15, lambda c, t: c.barrow(t)),
    ('Farm_BarrowWalk', 1.08, 30, lambda c, t: c.barrow(t, 1.08)),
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
    if extras.get('lef_fingers') != FINGER_VERSION:
        J = g.acc(prim['attributes']['JOINTS_0']).astype(int); W = g.acc(prim['attributes']['WEIGHTS_0']).astype(float)
        J2, W2, nm = rerig_fingers(g, rig, P, I, J, W)
        g.write_acc(prim['attributes']['JOINTS_0'], J2); g.write_acc(prim['attributes']['WEIGHTS_0'], W2)
        extras['lef_fingers'] = FINGER_VERSION
        print(name, 'prsty:', nm)
        rig = Rig(g)
    if extras.get('lef_torso') != TORSO_VERSION:
        J = g.acc(prim['attributes']['JOINTS_0']).astype(int); W = g.acc(prim['attributes']['WEIGHTS_0']).astype(float)
        J, W, ns = strip_false_limb_weights(rig, P, I, J, W)
        print(name, 'falešné váhy končetin odebrány:', ns, 'vrcholů')
        J2, W2, nm = smooth_torso_weights(rig, P, J, W, I)
        g.write_acc(prim['attributes']['JOINTS_0'], J2); g.write_acc(prim['attributes']['WEIGHTS_0'], W2)
        extras['lef_torso'] = TORSO_VERSION
        print(name, 'trup vyhlazen:', nm, 'vrcholů')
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
    extras['lef_barrow'] = {k: round(float(v), 4) for k, v in clips.barrow_spec()['frac'].items()}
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

    def draw(polys, yaw, size=(420, 640), center=(0, 1.0, 0), scale=None, focus=None):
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
            if focus is not None:
                fv = np.asarray(focus) @ Rm.T
                px = (Xv[:, 0] - fv[0]) * scale + size[0] / 2; py = size[1] / 2 - (Xv[:, 1] - fv[1]) * scale
            else:
                px = (Xv[:, 0] - center[0]) * scale + size[0] / 2; py = size[1] - 20 - (Xv[:, 1]) * scale
            allf.append((dep, px, py, Ii, col))
        deps = np.concatenate([f[0] for f in allf]); src = np.concatenate([np.full(len(f[0]), i) for i, f in enumerate(allf)])
        idx = np.concatenate([np.arange(len(f[0])) for f in allf])
        for o in np.argsort(deps):
            dep, px, py, Ii, col = allf[src[o]]; t = Ii[idx[o]]
            d.polygon([(px[t[0]], py[t[0]]), (px[t[1]], py[t[1]]), (px[t[2]], py[t[2]])], fill=tuple(col[idx[o]]))
        if focus is None: d.line([(0, size[1] - 20), (size[0], size[1] - 20)], fill=(90, 90, 90))
        return img

    def tool_mesh(tname, mode, WP, WR):
        tg = grip[tname][mode]; Pm, uv, Ii, tx = tools[tname]
        hs = rig.n('handslot.r')
        q = zyx_q(*tg['rot'])
        V = qrot(np.broadcast_to(WR[hs], (len(Pm), 4)), qrot(np.broadcast_to(q, (len(Pm), 4)), Pm * grip[tname]['k']) + np.array(tg['pos'])) + WP[hs]
        return (V, Ii, uv, tx)

    # kolečko: stejný výpočet jako lef/farm.lua (rukojeti v rukou podle lef_barrow, kolo na rovné zemi y = 0)
    bspec = j['asset']['extras'].get('lef_barrow')
    def barrow_mesh():
        bg = GLB(os.path.join(TOOLS, 'wheelbarrow.glb')); bp = bg.j['meshes'][0]['primitives'][0]
        Pm = bg.acc(bp['attributes']['POSITION']).astype(float); sc = 0.72 / (Pm[:, 1].max() - Pm[:, 1].min())
        bb = bg.j['bufferViews'][bg.j['images'][bg.j['textures'][bg.j['materials'][bp.get('material', 0)]['pbrMetallicRoughness']['baseColorTexture']['index']]['source']]['bufferView']]
        bt = np.asarray(Image.open(io.BytesIO(bytes(bg.bin[bb.get('byteOffset', 0):bb.get('byteOffset', 0) + bb['byteLength']]))).convert('RGB').resize((256, 256)))
        fit = FIT['woman' if name.startswith('woman') else 'man']; Hm = height_mesh(rig); m2u = Hm / fit
        wheel, gripm = np.array([0.548, -0.3626]), np.array([-0.652, 0.293])
        gv = gripm - wheel; glen = np.linalg.norm(gv); gang = math.atan2(gv[1], gv[0])
        fwd, up = bspec['fwd'] * fit, bspec['up'] * fit
        dh = min(glen - 0.01, up); L = math.sqrt(glen ** 2 - dh ** 2)
        th = math.atan2(dh, -L) - gang
        c, s_ = math.cos(th), math.sin(th)
        w = np.array([wheel[0] * c - wheel[1] * s_, wheel[0] * s_ + wheel[1] * c])
        ox, oy = fwd + L - w[0], -w[1]
        M = Pm * sc
        X = M[:, 0] * c - M[:, 1] * s_; Y_ = M[:, 0] * s_ + M[:, 1] * c
        # model +X -> postava +Z (dopředu), model +Z -> postava -X
        V = np.stack([-M[:, 2], Y_ + oy, X + ox], 1) * m2u
        return (V, bg.acc(bp['indices']).reshape(-1, 3).astype(int), bg.acc(bp['attributes']['TEXCOORD_0']).astype(float), bt)
    bmesh = barrow_mesh() if bspec else None

    shots = [('Farm_Idle', [0.0], None, (0, 90)), ('Farm_Walk', [0, 0.18, 0.36, 0.54, 0.72, 0.9], None, (90,)), ('Farm_Walk', [0, 0.27, 0.54, 0.81], None, (0,)),
             ('Farm_Run', [0, 0.12, 0.24, 0.36, 0.48, 0.6], None, (90,)), ('Farm_Carry', [0.0, 0.3], None, (90,)),
             ('Farm_Hold', [0.0], 'scythe', (0, 90, 35)), ('Farm_HoldWalk', [0.0, 0.27, 0.54], 'scythe', (60,)),
             ('Farm_Mow', [0, 0.25, 0.5, 0.75, 1.0, 1.25], 'scythe', (20,)), ('Farm_Mow', [0, 0.5, 1.0], 'scythe', (100,)),
             ('Farm_Fork', [0, 0.35, 0.75, 1.0], 'pitchfork', (60,))]
    if bmesh is not None:
        shots += [('Farm_Barrow', [0.0], 'barrow', (90, 40, -40)), ('Farm_BarrowWalk', [0, 0.27, 0.54, 0.81], 'barrow', (90,))]
    rows = []
    for an, times, tool, yaws in shots:
        ims = []
        for t in times:
            T, R = sample(an, t); V, WP, WR = skin(T, R)
            polys = [(V, I, UV, tex)]
            if tool == 'barrow': polys.append(bmesh)
            elif tool: polys.append(tool_mesh(tool, 'work' if an in ('Farm_Mow', 'Farm_Fork') else 'hold', WP, WR))
            for y in yaws: ims.append(draw(polys, y))
        row = Image.new('RGB', (420 * len(ims), 640))
        for i, im in enumerate(ims): row.paste(im, (420 * i, 0))
        row.save(os.path.join(outdir, '%s_%s.png' % (name, an + {100: '_bok', 0: '_zepredu'}.get(yaws[0], '') if (an == 'Farm_Walk' or yaws[0] == 100) else an)))
    # detail rukou: (klip, čas, nástroj, kost, pohledy)
    ims = []
    for an, t, tool, bone, yaws in (('Farm_Hold', 0.0, 'scythe', 'hand_r', (-90, -30, 30)), ('Farm_Mow', 0.0, 'scythe', 'hand_r', (0, 60)),
                                    ('Farm_Mow', 0.0, 'scythe', 'hand_l', (0, 60, 120)), ('Farm_Mow', 0.8, 'scythe', 'hand_l', (0, 60)),
                                    ('Farm_Fork', 0.4, 'pitchfork', 'hand_l', (0, 60))) + ((('Farm_Barrow', 0.0, 'barrow', 'hand_r', (60, 140)),) if bmesh is not None else ()):
        T, R = sample(an, t); V, WP, WR = skin(T, R)
        polys = [(V, I, UV, tex)]
        if tool == 'barrow': polys.append(bmesh)
        elif tool: polys.append(tool_mesh(tool, 'work' if an in ('Farm_Mow', 'Farm_Fork') else 'hold', WP, WR))
        for y in yaws: ims.append(draw(polys, y, size=(360, 360), scale=1800, focus=WP[rig.n(bone)]))
    row = Image.new('RGB', (360 * 6, 360 * ((len(ims) + 5) // 6)))
    for i, im in enumerate(ims): row.paste(im, (360 * (i % 6), 360 * (i // 6)))
    row.save(os.path.join(outdir, '%s_ruce.png' % name))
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
        b = g.j['asset']['extras'].get('lef_barrow')
        if b:
            # hra (spawn s fit) dá do počátku entity spodek a STŘED obrysu modelu -> přepočet vzdálenosti dopředu
            allp = np.concatenate([g.acc(pr['attributes']['POSITION']).astype(float) for me in g.j['meshes'] for pr in me['primitives']])
            hgt = allp[:, 1].max() - allp[:, 1].min(); cz = (allp[:, 2].max() + allp[:, 2].min()) * 0.5
            lines.append('        barrow = { side = %.4f, fwd = %.4f, up = %.4f },   -- úchop kolečka (zlomky výšky postavy, souřadnice hry)'
                         % (b['side'], b['fwd'] - cz / hgt, b['up']))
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
    if not only_preview: shorten_snath()
    for m in (args or MODELS):
        if only_preview: render_preview(m, prev)
        else: process(m, prev)
    if not only_preview: write_grips_lua()
