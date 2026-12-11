"""All of Scachs' rendered art, with Cycles.
Blender -b -P gems.py -- <out dir> <job[,job]> [--res 700] [--samples 128] [--elev 12] [--wide 1.0] [--sway N]
A job is piece:material (n:emerald, q:maple), icon:<name>-<material> (icon:book-sapphire), stone:<move class> or tiles:<wood|marble>, or mesh:<piece> for the
real-time models (mesh:x also breaks the rough stone into the shards it flies apart in).
"""
import math
import random
import struct
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector
from mathutils import noise as noise_
from mathutils.geometry import delaunay_2d_cdt

argv = sys.argv[sys.argv.index('--') + 1:]
OUT, JOBS = argv[0], [j.split(':') for j in argv[1].split(',')]
opt = lambda k, d: type(d)(argv[argv.index(k) + 1]) if k in argv else d
RES, SAMPLES, ELEV, AZ = opt('--res', 700), opt('--samples', 128), opt('--elev', 12.0), opt('--az', 0.0)

# absorption colour, absorption density, glow colour, glow strength, ior
GEMS = {
    'rose':       ((1.00, 0.52, 0.66), 0.75, (0.95, 0.35, 0.55), 0.14, 1.55),
    'citrine':    ((1.00, 0.86, 0.12), 0.90, (1.00, 0.72, 0.02), 0.14, 1.55),
    'tanzanite':  ((0.28, 0.20, 0.98), 1.10, (0.30, 0.12, 0.95), 0.18, 1.69),
    'fireopal':   ((1.00, 0.30, 0.05), 1.00, (1.00, 0.22, 0.02), 0.20, 1.45),
    'diamond':    ((0.93, 0.97, 1.00), 0.15, (0.55, 0.70, 1.00), 0.10, 1.85),
    'obsidian':   ((0.10, 0.07, 0.22), 2.40, (0.20, 0.10, 0.55), 0.05, 1.75),
    'aquamarine': ((0.22, 0.82, 0.95), 0.95, (0.10, 0.65, 0.90), 0.16, 1.62),
    'emerald':    ((0.05, 0.80, 0.38), 1.15, (0.02, 0.70, 0.30), 0.16, 1.62),
    'amethyst':   ((0.55, 0.18, 0.92), 1.15, (0.45, 0.10, 0.85), 0.18, 1.62),
    'sapphire':   ((0.07, 0.26, 0.95), 1.25, (0.03, 0.18, 0.90), 0.20, 1.76),
    'ruby':       ((0.95, 0.04, 0.17), 1.20, (0.90, 0.02, 0.12), 0.18, 1.76),
    'topaz':      ((1.00, 0.62, 0.10), 0.95, (1.00, 0.45, 0.05), 0.14, 1.72),
}

SIDES = 10
SMOOTH_SETS = ('maple', 'walnut', 'carrara', 'marquina', 'porcelain', 'graphite')
SMOOTH = False   # turned wood and stone: round, not cut
BOARDCUT = False  # --board: pieces for the squares, with bold silhouettes and few large facets


def obj_from(bm, name):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob


def lathe(profile, sides=SIDES, twist=0.0, name='lathe'):
    """profile: (radius, z) from bottom to top. Alternate rings are rotated by `twist`
    of a side, which breaks the faces into triangles that catch light like a cut stone."""
    if SMOOTH:
        sides, twist = 72, 0.0
    elif BOARDCUT and sides in (SIDES, 12):
        sides, twist = 8, 0.0      # straight facets: cut glass, not static
    bm = bmesh.new()
    rings = []
    for i, (r, z) in enumerate(profile):
        off = (i % 2) * twist * math.tau / sides
        rings.append([bm.verts.new((r * math.cos(k * math.tau / sides + off), r * math.sin(k * math.tau / sides + off), z))
                      for k in range(sides)])
    for a, b in zip(rings, rings[1:]):
        for k in range(sides):
            n = (k + 1) % sides
            if twist:
                bm.faces.new((a[k], a[n], b[k]))
                bm.faces.new((a[n], b[n], b[k]))
            else:
                bm.faces.new((a[k], a[n], b[n], b[k]))
    bm.faces.new(rings[0][::-1])
    bm.faces.new(rings[-1])
    return obj_from(bm, name)


def gemball(r, z, name='ball', squash=1.0, x=0.0, y=0.0):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=5 if SMOOTH else 2, radius=r * (1.08 if BOARDCUT else 1.0))
    for v in bm.verts:
        v.co.z *= squash
        v.co += Vector((x, y, z))
    return obj_from(bm, name)


def box(sx, sy, sz, loc, rot=(0, 0, 0), name='box'):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts:
        v.co.x *= sx
        v.co.y *= sy
        v.co.z *= sz
    ob = obj_from(bm, name)
    ob.location, ob.rotation_euler = loc, rot
    return ob


def boolean(base, others, op):
    for o in others:
        m = base.modifiers.new(op, 'BOOLEAN')
        m.operation, m.object, m.solver = op, o, 'EXACT'
        bpy.context.view_layer.objects.active = base
        bpy.ops.object.modifier_apply(modifier=m.name)
        bpy.data.objects.remove(o, do_unlink=True)
    return base


BASE = [(0.56, 0.00), (0.62, 0.07), (0.60, 0.16), (0.46, 0.22), (0.47, 0.30)]


def pawn():
    body = lathe(BASE + [(0.30, 0.42), (0.17, 0.92), (0.34, 0.99), (0.34, 1.06), (0.15, 1.13)], twist=0.25)
    return boolean(body, [gemball(0.31, 1.35)], 'UNION')


def rook():
    body = lathe(BASE + [(0.38, 0.40), (0.31, 1.12), (0.45, 1.24), (0.48, 1.38), (0.48, 1.66)], twist=0.5, sides=12)
    boolean(body, [lathe([(0.31, 1.48), (0.31, 2.0)], sides=12)], 'DIFFERENCE')
    cuts = [box(0.20, 1.4, 0.30, (0, 0, 1.70), (0, 0, a)) for a in (math.radians(15), math.radians(75), math.radians(135))]
    return boolean(body, cuts, 'DIFFERENCE')


def bishop():
    body = lathe(BASE + [(0.31, 0.42), (0.17, 1.02), (0.37, 1.10), (0.37, 1.18), (0.20, 1.25)], twist=0.25)
    head = lathe([(0.20, 1.22), (0.35, 1.42), (0.36, 1.58), (0.27, 1.80), (0.13, 1.98), (0.04, 2.05)], twist=0.5)
    boolean(head, [box(0.075, 1.0, 0.62, (0.15, 0, 1.84), (0, math.radians(38), 0))], 'DIFFERENCE')
    return boolean(body, [head, gemball(0.105, 2.12)], 'UNION')


def queen():
    body = lathe(BASE + [(0.33, 0.44), (0.18, 1.32), (0.39, 1.41), (0.39, 1.49), (0.24, 1.56),
                         (0.30, 1.72), (0.50, 2.06)], twist=0.25)
    boolean(body, [lathe([(0.10, 1.86), (0.42, 2.12)])], 'DIFFERENCE')
    pearls = [gemball(0.085, 2.11, x=0.46 * math.cos(k * math.tau / 8), y=0.46 * math.sin(k * math.tau / 8)) for k in range(8)]
    dome = lathe([(0.20, 1.84), (0.22, 2.02), (0.10, 2.16)])
    return boolean(body, pearls + [dome, gemball(0.12, 2.26)], 'UNION')


def king():
    body = lathe(BASE + [(0.35, 0.44), (0.21, 1.36), (0.42, 1.45), (0.42, 1.53), (0.27, 1.60),
                         (0.31, 1.76), (0.46, 2.04), (0.44, 2.12), (0.20, 2.20)], twist=0.25)
    up = lathe([(0.05, 2.16), (0.11, 2.30), (0.085, 2.50), (0.12, 2.64), (0.02, 2.74)], sides=6, twist=0.5)
    arm = lathe([(0.02, -0.28), (0.11, -0.18), (0.075, 0.0), (0.11, 0.18), (0.02, 0.28)], sides=6, twist=0.5)
    arm.location, arm.rotation_euler = (0, 0, 2.47), (0, math.pi / 2, 0)
    cross = [up, arm]
    return boolean(body, cross, 'UNION')


# Knight head, side view (x, z), facing left. Drawn for this app.
KNIGHT = [(0.34, 0.30), (0.40, 0.55), (0.45, 0.88), (0.43, 1.20), (0.34, 1.50), (0.20, 1.72), (0.17, 2.00),
          (0.04, 1.82), (-0.06, 1.98), (-0.12, 1.76), (-0.26, 1.62), (-0.40, 1.40), (-0.56, 1.18), (-0.58, 1.02),
          (-0.48, 0.93), (-0.36, 0.98), (-0.20, 1.10), (-0.04, 1.14), (-0.10, 0.96), (-0.24, 0.76), (-0.34, 0.52),
          (-0.36, 0.30)]


# interior points of the knight's face (x, z, depth): they cut the flat side into facets
FACETS = [(0.20, 0.46, 0.27), (-0.13, 0.46, 0.25), (0.06, 0.72, 0.33), (0.27, 0.92, 0.30), (-0.08, 0.98, 0.24),
          (0.15, 1.18, 0.34), (0.26, 1.46, 0.27), (-0.07, 1.36, 0.33), (0.07, 1.64, 0.26), (-0.28, 1.28, 0.27),
          (-0.42, 1.10, 0.20)]


def smooth_outline(points, steps=6, sharp=(6, 8)):
    """Catmull-Rom through the outline; the ear tips stay pointed."""
    n, out = len(points), []
    for i in range(n):
        p0, p1, p2, p3 = (Vector(points[(i + k - 1) % n]) for k in range(4))
        if i in sharp:
            p0 = p1
        if (i + 1) % n in sharp:
            p3 = p2
        for j in range(steps):
            t = j / steps
            v = 0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3)
            out.append((v.x, v.y))
    return out


def smooth_knight():
    outline = smooth_outline(KNIGHT)
    bm = bmesh.new()
    face = bm.faces.new([bm.verts.new((x, -0.2, z)) for x, z in outline])
    ext = bmesh.ops.extrude_face_region(bm, geom=[face])
    bmesh.ops.translate(bm, verts=[v for v in ext['geom'] if isinstance(v, bmesh.types.BMVert)], vec=(0, 0.4, 0))
    head = obj_from(bm, 'head')
    m = head.modifiers.new('round', 'BEVEL')
    m.width, m.segments, m.limit_method, m.angle_limit = 0.11, 6, 'ANGLE', math.radians(50)
    bpy.context.view_layer.objects.active = head
    bpy.ops.object.modifier_apply(modifier=m.name)
    eye = lathe([(0.05, -0.5), (0.05, 0.5)])
    eye.location, eye.rotation_euler = (-0.17, 0, 1.47), (math.pi / 2, 0, 0)
    boolean(head, [eye], 'DIFFERENCE')
    return boolean(lathe(BASE + [(0.44, 0.36)]), [head], 'UNION')


def apply(ob, modifier):
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def sculpted_knight():
    """A horse's head with volume: thick neck, tapering muzzle, thin ears, a combed mane and carved eyes."""
    outline = smooth_outline(KNIGHT)
    bm = bmesh.new()
    face = bm.faces.new([bm.verts.new((x, -0.30, z)) for x, z in outline])
    ext = bmesh.ops.extrude_face_region(bm, geom=[face])
    bmesh.ops.translate(bm, verts=[v for v in ext['geom'] if isinstance(v, bmesh.types.BMVert)], vec=(0, 0.60, 0))
    head = obj_from(bm, 'head')
    m = head.modifiers.new('remesh', 'REMESH')
    m.mode, m.voxel_size = 'VOXEL', 0.028
    apply(head, m)
    step = lambda a, b, x: max(0.0, min(1.0, (x - a) / (b - a)))
    for v in head.data.vertices:
        x, y, z = v.co
        thick = 1.0
        thick *= 1.0 - 0.38 * step(-0.12, -0.55, x)                     # muzzle
        thick *= 1.0 - 0.55 * step(1.68, 1.98, z)                       # ears
        thick *= 1.0 - 0.30 * step(0.12, 0.44, x)                       # mane
        thick *= 1.0 + 0.22 * step(1.0, 0.40, z)                        # chest
        thick *= 1.0 - 0.16 * math.exp(-((x + 0.04) ** 2 + (z - 1.16) ** 2) / 0.02)   # under the jaw
        v.co.y = y * thick
    m = head.modifiers.new('smooth', 'SMOOTH')
    m.factor, m.iterations = 0.9, 14
    apply(head, m)
    carve = []
    for side in (-1, 1):
        carve.append(gemball(0.085, 1.48, x=-0.13, y=side * 0.285))    # eyes
        carve.append(gemball(0.045, 1.06, x=-0.47, y=side * 0.19))     # nostrils
    for i, (x, z) in enumerate([(0.40, 1.58), (0.47, 1.36), (0.50, 1.12), (0.51, 0.88), (0.49, 0.66)]):
        carve.append(box(0.20, 0.9, 0.045, (x, 0, z), (0, math.radians(-34 - i * 2), 0)))
    boolean(head, carve, 'DIFFERENCE')
    if not SMOOTH:
        m = head.modifiers.new('cut', 'DECIMATE')
        m.ratio = 0.028
        apply(head, m)
    return boolean(lathe(BASE + [(0.44, 0.36)]), [head], 'UNION')


def knight():
    if BOARDCUT:
        return sculpted_knight()
    if SMOOTH:
        return smooth_knight()
    n = len(KNIGHT)
    pts = [Vector(p) for p in KNIGHT] + [Vector(f[:2]) for f in FACETS]
    verts, _, faces, orig, _, _ = delaunay_2d_cdt(pts, [], [list(range(n))], 1, 1e-6)
    depth = [FACETS[o[0] - n][2] if o and o[0] >= n else 0.10 for o in orig]
    bm = bmesh.new()
    front = [bm.verts.new((v.x, -d, v.y)) for v, d in zip(verts, depth)]
    back = [bm.verts.new((v.x, d, v.y)) for v, d in zip(verts, depth)]
    edges = {}
    for f in faces:
        bm.faces.new([front[i] for i in f])
        bm.faces.new([back[i] for i in reversed(f)])
        for e in zip(f, f[1:] + f[:1]):
            edges[e] = edges.get(e, 0) + 1
    for i, j in [e for e in edges if (e[1], e[0]) not in edges]:
        bm.faces.new((front[j], front[i], back[i], back[j]))
    head = obj_from(bm, 'head')
    boolean(head, [box(0.11, 0.9, 0.05, (-0.17, 0, 1.47), (0, math.radians(35), 0))], 'DIFFERENCE')
    return boolean(lathe(BASE + [(0.44, 0.36)], twist=0.25), [head], 'UNION')


def rough():
    """An uncut stone: a broken lump sitting on a flat face, waiting to be cut."""
    from mathutils import noise
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
    for v in bm.verts:
        n = v.co.normalized()
        cells = noise.voronoi(n * 1.7 + Vector((4.1, 1.3, 7.9)))[0]
        v.co = n * (0.82 + (cells[1] - cells[0]) * 0.42 + noise.fractal(n * 2.2, 0.9, 2.1, 4) * 0.12)
        v.co.x *= 0.98
        v.co.y *= 0.88
        v.co.z *= 1.04
        v.co.z = max(v.co.z + 0.86, 0.0)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.03)
    return obj_from(bm, 'rough')


PIECES = {'p': pawn, 'n': knight, 'b': bishop, 'r': rook, 'q': queen, 'k': king, 'x': rough}


def gem_material(name):
    colour, density, glow, strength, ior = GEMS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    N = nt.nodes.new
    out = N('ShaderNodeOutputMaterial')
    # Three slightly different refractions, one per channel: the "fire" of a cut stone.
    glass = []
    for i, c in enumerate([(1, 0, 0, 1), (0, 1, 0, 1), (0, 0, 1, 1)]):
        g = N('ShaderNodeBsdfGlass')
        g.inputs['Color'].default_value = c
        g.inputs['Roughness'].default_value = 0.008
        g.inputs['IOR'].default_value = ior + (i - 1) * 0.035
        glass.append(g)
    a1, a2 = N('ShaderNodeAddShader'), N('ShaderNodeAddShader')
    nt.links.new(glass[0].outputs[0], a1.inputs[0])
    nt.links.new(glass[1].outputs[0], a1.inputs[1])
    nt.links.new(a1.outputs[0], a2.inputs[0])
    nt.links.new(glass[2].outputs[0], a2.inputs[1])
    nt.links.new(a2.outputs[0], out.inputs['Surface'])
    ab, em, add = N('ShaderNodeVolumeAbsorption'), N('ShaderNodeEmission'), N('ShaderNodeAddShader')
    ab.inputs['Color'].default_value = (*colour, 1)
    ab.inputs['Density'].default_value = density
    em.inputs['Color'].default_value = (*glow, 1)
    em.inputs['Strength'].default_value = strength
    nt.links.new(ab.outputs[0], add.inputs[0])
    nt.links.new(em.outputs[0], add.inputs[1])
    nt.links.new(add.outputs[0], out.inputs['Volume'])
    return m


# Board pieces must read at 45 pt: same cut, but opaque enough to hold a silhouette.
BOARD = {'pearl': ((0.93, 0.93, 0.99), 0.42, 0.09, 0.40), 'onyx': ((0.012, 0.010, 0.030), 0.55, 0.07, 0.10),
         'porcelain': ((0.80, 0.80, 0.78), 0.0, 0.36, 0.0), 'graphite': ((0.028, 0.031, 0.038), 0.45, 0.33, 0.0)}


def board_material(name):
    colour, metallic, rough, glass_mix = BOARD[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    N = nt.nodes.new
    out, pr, gl, mix = (N('ShaderNodeOutputMaterial'), N('ShaderNodeBsdfPrincipled'), N('ShaderNodeBsdfGlass'),
                        N('ShaderNodeMixShader'))
    pr.inputs['Base Color'].default_value = (*colour, 1)
    pr.inputs['Metallic'].default_value = metallic
    pr.inputs['Roughness'].default_value = rough
    pr.inputs['Coat Weight'].default_value = 1.0
    if name == 'pearl':
        pr.inputs['Emission Color'].default_value = (0.75, 0.76, 0.9, 1)
        pr.inputs['Emission Strength'].default_value = 0.09
    gl.inputs['IOR'].default_value = 1.7
    gl.inputs['Roughness'].default_value = 0.02
    mix.inputs[0].default_value = glass_mix
    nt.links.new(pr.outputs[0], mix.inputs[1])
    nt.links.new(gl.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs['Surface'])
    return m


def ramp_material(name, nodes_setup, roughness, coat, spec=0.5):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out, pr = nt.nodes.new('ShaderNodeOutputMaterial'), nt.nodes.new('ShaderNodeBsdfPrincipled')
    pr.inputs['Roughness'].default_value = roughness
    pr.inputs['Coat Weight'].default_value = coat
    pr.inputs['Specular IOR Level'].default_value = spec
    pr.inputs['Coat Roughness'].default_value = 0.06
    nt.links.new(nodes_setup(nt), pr.inputs['Base Color'])
    nt.links.new(pr.outputs[0], out.inputs['Surface'])
    return m


def coords(nt, scale, offset, rotation=(0, 0, 0)):
    tc, mp = nt.nodes.new('ShaderNodeTexCoord'), nt.nodes.new('ShaderNodeMapping')
    mp.inputs['Scale'].default_value = scale
    mp.inputs['Location'].default_value = offset
    mp.inputs['Rotation'].default_value = rotation
    nt.links.new(tc.outputs['Object'], mp.inputs['Vector'])
    return mp.outputs[0]


def ramp(nt, source, stops):
    r = nt.nodes.new('ShaderNodeValToRGB')
    els = r.color_ramp.elements
    els[0].position, els[0].color = stops[0][0], (*stops[0][1], 1)
    els[1].position, els[1].color = stops[-1][0], (*stops[-1][1], 1)
    for pos, col in stops[1:-1]:
        els.new(pos).color = (*col, 1)
    nt.links.new(source, r.inputs[0])
    return r.outputs[0]


def noise(nt, vector, scale, detail, distortion=0.0, rough=0.55):
    n = nt.nodes.new('ShaderNodeTexNoise')
    n.inputs['Scale'].default_value = scale
    n.inputs['Detail'].default_value = detail
    n.inputs['Distortion'].default_value = distortion
    n.inputs['Roughness'].default_value = rough
    nt.links.new(vector, n.inputs['Vector'])
    return n.outputs['Fac']


# light wood, dark grain
WOODS = {'maple': ((0.74, 0.50, 0.25), (0.46, 0.25, 0.09)), 'walnut': ((0.135, 0.052, 0.019), (0.022, 0.008, 0.004)),
         'tilemaple': ((0.39, 0.22, 0.09), (0.28, 0.145, 0.055)), 'tilewalnut': ((0.135, 0.056, 0.022), (0.070, 0.028, 0.012))}
# ground, vein
MARBLES = {'carrara': ((0.80, 0.79, 0.76), (0.20, 0.21, 0.24)), 'marquina': ((0.007, 0.007, 0.009), (0.55, 0.52, 0.46)),
           'tilecarrara': ((0.37, 0.35, 0.31), (0.22, 0.205, 0.185)), 'tileverde': ((0.016, 0.095, 0.068), (0.13, 0.27, 0.20))}


def wood_material(name, offset=(0, 0, 0), rotation=(0, 0, 0), stretch=(7, 7, 0.7), flat=False):
    light, dark = WOODS[name]
    mid = tuple((a + b) / 2 for a, b in zip(light, dark))
    def setup(nt):
        v = coords(nt, stretch, offset, rotation)
        return ramp(nt, noise(nt, v, 1.0, 5.0, 0.9), [(0.36, dark), (0.46, light), (0.52, mid), (0.58, light), (0.70, dark)])
    return ramp_material(name, setup, 0.55, 0.0, 0.15) if flat else ramp_material(name, setup, 0.30, 0.8)


def marble_material(name, offset=(0, 0, 0), scale=1.0, flat=False):
    ground, vein = MARBLES[name]
    soft = tuple(g + (v - g) * 0.22 for g, v in zip(ground, vein))
    def setup(nt):
        v = coords(nt, (scale, scale, scale * 0.8), offset, (0.5, 0.3, 0.2))
        return ramp(nt, noise(nt, v, 1.0, 8.0, 1.1 if flat else 1.6, 0.58), [(0.42, ground), (0.488, soft), (0.50, vein), (0.508, soft), (0.58, ground)])
    return ramp_material(name, setup, 0.55, 0.0, 0.15) if flat else ramp_material(name, setup, 0.10, 1.0)


def special(name):
    """Minerals a clear-cut glass can't do: opaque or layered stones and metal."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    pr = nt.nodes['Principled BSDF']
    N = nt.nodes.new
    tc = N('ShaderNodeTexCoord')
    def ramp(source, stops):
        r = N('ShaderNodeValToRGB')
        e = r.color_ramp.elements
        e[0].position, e[0].color = stops[0][0], (*stops[0][1], 1)
        e[1].position, e[1].color = stops[-1][0], (*stops[-1][1], 1)
        for at, col in stops[1:-1]:
            n = e.new(at)
            n.color = (*col, 1)
        nt.links.new(source, r.inputs['Fac'])
        return r.outputs['Color']
    def noise(scale, detail=8.0, distortion=0.0):
        n = N('ShaderNodeTexNoise')
        n.inputs['Scale'].default_value, n.inputs['Detail'].default_value = scale, detail
        n.inputs['Distortion'].default_value = distortion
        nt.links.new(tc.outputs['Object'], n.inputs['Vector'])
        return n.outputs['Fac']
    if name == 'jade':
        nt.links.new(ramp(noise(1.6, 10, 1.4), [(0.35, (0.012, 0.10, 0.045)), (0.52, (0.07, 0.36, 0.17)), (0.70, (0.45, 0.72, 0.45))]), pr.inputs['Base Color'])
        pr.inputs['Roughness'].default_value = 0.14
        pr.inputs['Coat Weight'].default_value = 1.0
        pr.inputs['Subsurface Weight'].default_value = 0.35
        pr.inputs['Subsurface Scale'].default_value = 0.25
        nt.links.new(ramp(noise(1.6, 10, 1.4), [(0.4, (0.0, 0.05, 0.02)), (0.75, (0.08, 0.30, 0.14))]), pr.inputs['Emission Color'])
        pr.inputs['Emission Strength'].default_value = 0.35
    elif name == 'lapis':
        gold = ramp(noise(26, 2), [(0.0, (0.004, 0.016, 0.19)), (0.66, (0.012, 0.045, 0.40)), (0.70, (0.95, 0.66, 0.18)), (1.0, (0.95, 0.66, 0.18))])
        nt.links.new(gold, pr.inputs['Base Color'])
        nt.links.new(ramp(noise(26, 2), [(0.66, (0, 0, 0)), (0.71, (1, 1, 1))]), pr.inputs['Metallic'])
        pr.inputs['Roughness'].default_value = 0.16
        pr.inputs['Coat Weight'].default_value = 1.0
    elif name == 'opal':
        play = ramp(noise(2.6, 3, 0.8), [(0.30, (0.20, 0.75, 0.95)), (0.42, (0.35, 0.95, 0.55)), (0.50, (0.98, 0.86, 0.30)), (0.58, (1.0, 0.42, 0.62)), (0.70, (0.55, 0.40, 1.0))])
        mix = N('ShaderNodeMix')
        mix.data_type = 'RGBA'
        mix.inputs['A'].default_value = (0.82, 0.86, 0.92, 1)
        nt.links.new(ramp(noise(5.5, 2), [(0.40, (0, 0, 0)), (0.62, (1, 1, 1))]), mix.inputs['Factor'])
        nt.links.new(play, mix.inputs['B'])
        nt.links.new(mix.outputs['Result'], pr.inputs['Base Color'])
        nt.links.new(mix.outputs['Result'], pr.inputs['Emission Color'])
        pr.inputs['Emission Strength'].default_value = 0.30
        pr.inputs['Roughness'].default_value = 0.06
        pr.inputs['Coat Weight'].default_value = 1.0
        pr.inputs['Transmission Weight'].default_value = 0.35
    elif name == 'gold':
        pr.inputs['Base Color'].default_value = (1.0, 0.66, 0.22, 1)
        pr.inputs['Metallic'].default_value = 1.0
        pr.inputs['Roughness'].default_value = 0.14
    elif name == 'melon':
        # Watermelon tourmaline: green at the foot, rose at the head.
        sep = N('ShaderNodeSeparateXYZ')
        nt.links.new(tc.outputs['Object'], sep.inputs[0])
        div = N('ShaderNodeMath')
        div.operation = 'DIVIDE'
        div.inputs[1].default_value = 2.2
        nt.links.new(sep.outputs['Z'], div.inputs[0])
        col = ramp(div.outputs[0], [(0.20, (0.02, 0.55, 0.22)), (0.45, (0.55, 0.85, 0.45)), (0.55, (0.98, 0.72, 0.68)), (0.80, (0.95, 0.10, 0.36))])
        nt.links.new(col, pr.inputs['Base Color'])
        nt.links.new(col, pr.inputs['Emission Color'])
        pr.inputs['Emission Strength'].default_value = 0.22
        pr.inputs['Transmission Weight'].default_value = 0.85
        pr.inputs['Roughness'].default_value = 0.02
        pr.inputs['IOR'].default_value = 1.62
    return m


SPECIAL = ('jade', 'lapis', 'opal', 'gold', 'melon')


def any_material(name, seed):
    if name in SPECIAL:
        return special(name)
    if name in BOARD:
        return board_material(name)
    if name in WOODS:
        return wood_material(name, (seed * 3.1, seed * 1.7, seed * 0.9))
    if name in MARBLES:
        return marble_material(name, (seed * 2.3, seed * 4.1, seed * 1.3))
    return gem_material(name)


STONES = {'brilliant': (0.05, 0.75, 0.62), 'great': (0.10, 0.36, 0.80), 'best': (0.16, 0.62, 0.06),
          'excellent': (0.28, 0.58, 0.08), 'good': (0.24, 0.42, 0.20), 'book': (0.55, 0.29, 0.13),
          'inaccuracy': (0.85, 0.52, 0.01), 'mistake': (0.85, 0.22, 0.01), 'miss': (0.85, 0.06, 0.10),
          'blunder': (0.62, 0.003, 0.012)}


def stone(name):
    """A round brilliant seen from above: the badge of a move class."""
    bm = bmesh.new()
    pts = [(0.52 * math.cos(k * math.tau / 8), 0.52 * math.sin(k * math.tau / 8), 0.36) for k in range(8)]
    pts += [(0.82 * math.cos((k + 0.5) * math.tau / 8), 0.82 * math.sin((k + 0.5) * math.tau / 8), 0.22) for k in range(8)]
    pts += [(math.cos(k * math.tau / 16), math.sin(k * math.tau / 16), z) for k in range(16) for z in (0.03, -0.03)]
    pts += [(0, 0, -0.7)]
    for p in pts:
        bm.verts.new(p)
    bmesh.ops.convex_hull(bm, input=bm.verts)
    ob = obj_from(bm, name)
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    pr = m.node_tree.nodes['Principled BSDF']
    c = STONES[name]
    pr.inputs['Base Color'].default_value = (*c, 1)
    pr.inputs['Metallic'].default_value = 0.8
    pr.inputs['Roughness'].default_value = 0.16
    pr.inputs['Emission Color'].default_value = (*c, 1)
    pr.inputs['Emission Strength'].default_value = 0.16
    ob.data.materials.append(m)
    return ob


def tiles(kind):
    """An 8x8 board seen from straight above, every square cut from a different part of the plank or slab."""
    names = ('tilemaple', 'tilewalnut') if kind == 'wood' else ('tilecarrara', 'tileverde')
    for y in range(8):
        for x in range(8):
            dark = (x + y) % 2
            bm = bmesh.new()
            bmesh.ops.create_cube(bm, size=1)
            for v in bm.verts:
                v.co.z *= 0.1
            ob = obj_from(bm, f's{x}{y}')
            ob.location = (x - 3.5, 3.5 - y, 0)
            bev = ob.modifiers.new('bevel', 'BEVEL')
            bev.width, bev.segments = 0.012, 2
            seed = x * 8 + y + 1
            offset = (seed * 1.37 % 11, seed * 2.91 % 13, seed * 0.53 % 7)
            if kind == 'wood':
                m = wood_material(names[dark], offset, (0, 0, math.radians((seed * 7) % 9 - 4)), (7, 0.7, 7), flat=True)
            else:
                m = marble_material(names[dark], offset, 1.1, flat=True)
            ob.data.materials.append(m)


def crag(size, loc, seed, material, rough=0.34):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=5, radius=1.0)
    off = Vector((seed * 1.7, seed * 3.1, seed * 0.9))
    for v in bm.verts:
        n = v.co.normalized()
        cells = noise_.voronoi(n * 1.9 + off)[0]
        push = (cells[1] - cells[0]) * rough * 1.4 + noise_.fractal(n * 2.6 + off, 0.9, 2.1, 4) * rough * 0.5
        v.co = n * (1.0 + push - rough * 0.35)
        v.co.x, v.co.y, v.co.z = v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]
    ob = obj_from(bm, 'crag')
    ob.location = loc
    ob.data.materials.append(material)
    return ob


def cluster(colour, state):
    """A tactical theme as a crystal growth: bare rock until you've tried it, a first shard, then the whole cluster."""
    rock = bpy.data.materials.new('rock')
    rock.use_nodes = True
    pr = rock.node_tree.nodes['Principled BSDF']
    pr.inputs['Base Color'].default_value = (0.060, 0.064, 0.076, 1)
    pr.inputs['Roughness'].default_value = 0.5
    crag((0.98, 0.78, 0.36), (0, 0, 0.1), 3, rock, 0.26)
    crag((0.40, 0.36, 0.24), (-0.74, -0.32, 0.03), 9, rock, 0.26)
    crag((0.34, 0.32, 0.20), (0.76, -0.2, 0.03), 14, rock, 0.26)
    if state == 'rough':
        return
    shards = [(0.00, 0.05, 0.30, 1.75, 0, 0), (-0.46, -0.05, 0.22, 1.15, -4, -24), (0.50, 0.00, 0.23, 1.30, -3, 22),
              (-0.18, -0.38, 0.17, 0.80, 22, -10), (0.28, -0.36, 0.15, 0.68, 20, 16), (-0.70, -0.20, 0.13, 0.60, 6, -42),
              (0.76, -0.12, 0.12, 0.55, 4, 44)]
    if state == 'half':
        shards = [(-0.05, -0.1, 0.24, 1.15, 0, -6), (0.40, -0.2, 0.14, 0.66, 8, 24)]
    glow = gem_material(colour)
    next(n for n in glow.node_tree.nodes if n.type == 'EMISSION').inputs['Strength'].default_value = 0.75
    lamp = bpy.data.lights.new('under', 'POINT')
    lamp.color, lamp.energy, lamp.shadow_soft_size = GEMS[colour][2], 22, 0.4
    under = bpy.data.objects.new('under', lamp)
    bpy.context.collection.objects.link(under)
    under.location = (0, -0.75, 0.75)
    for i, (x, y, r, h, rx, ry) in enumerate(shards):
        x, r, h = x * 1.12, r * 1.15, h * 1.12
        ob = lathe([(r * 0.8, -0.1), (r, h * 0.12), (r * 0.94, h * 0.68), (0.012, h)], sides=6, name=f'shard{i}')
        ob.location = (x, y, 0.34)
        ob.rotation_euler = (math.radians(rx), math.radians(ry), math.radians(i * 23))
        ob.data.materials.append(glow)


def top_camera(width, res):
    sc = bpy.context.scene
    cam = sc.camera.data
    cam.type, cam.ortho_scale = 'ORTHO', width
    sc.camera.location, sc.camera.rotation_euler = (0, 0, 10), (0, 0, 0)
    sc.render.resolution_x = sc.render.resolution_y = res


def calm_studio():
    """Soft neutral room for wood and stone; the gem studio's patches would look like stains on them."""
    w = bpy.data.worlds.new('calm')
    bpy.context.scene.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes['Background']
    bg.inputs['Color'].default_value = (0.30, 0.31, 0.36, 1)
    bg.inputs['Strength'].default_value = 1.0
    softbox(2.6, 3.4, 5.5, (1.0, 0.95, 0.88), (-3.4, -2.2, 3.2))
    softbox(0.5, 4.0, 7.0, (0.80, 0.88, 1.0), (3.2, 0.6, 1.8))
    softbox(3.0, 1.2, 3.2, (1.0, 1.0, 1.0), (0.4, 2.2, 4.0))
    softbox(0.7, 0.7, 14.0, (1, 1, 1), (-1.5, -3.5, 2.6))


def softbox(w, h, strength, colour, pos):
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=0.5)
    ob = obj_from(bm, 'softbox')
    ob.scale = (w, h, 1)
    ob.location = pos
    ob.rotation_euler = (Vector((0, 0, 1.1)) - Vector(pos)).to_track_quat('Z', 'Y').to_euler()
    m = bpy.data.materials.new('light')
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    e, out = nt.nodes.new('ShaderNodeEmission'), nt.nodes.new('ShaderNodeOutputMaterial')
    e.inputs['Color'].default_value = (*colour, 1)
    e.inputs['Strength'].default_value = strength
    nt.links.new(e.outputs[0], out.inputs[0])
    ob.data.materials.append(m)
    ob.visible_camera = False


def studio():
    w = bpy.data.worlds.new('w')
    bpy.context.scene.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    N = nt.nodes.new
    tc, noise, ramp, bg, out = (N('ShaderNodeTexCoord'), N('ShaderNodeTexNoise'), N('ShaderNodeValToRGB'),
                                N('ShaderNodeBackground'), N('ShaderNodeOutputWorld'))
    noise.inputs['Scale'].default_value = 2.6
    noise.inputs['Detail'].default_value = 0.0
    nt.links.new(tc.outputs['Generated'], noise.inputs['Vector'])
    nt.links.new(noise.outputs['Fac'], ramp.inputs[0])
    # Patches of dark and bright around the stone: without contrast glass reads as plastic.
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.40, (0.004, 0.004, 0.012, 1)
    els[1].position, els[1].color = 0.68, (0.55, 0.60, 0.80, 1)
    els.new(0.52).color = (0.05, 0.04, 0.12, 1)
    nt.links.new(ramp.outputs[0], bg.inputs['Color'])
    nt.links.new(bg.outputs[0], out.inputs[0])
    softbox(2.2, 3.2, 5.0, (1.0, 0.97, 0.93), (-3.4, -2.2, 3.2))
    softbox(0.5, 4.0, 9.0, (0.75, 0.86, 1.0), (3.2, 0.6, 1.8))
    softbox(0.35, 3.5, 7.0, (1.0, 0.72, 0.92), (-2.6, 2.4, 1.4))
    softbox(3.0, 1.2, 4.0, (1.0, 1.0, 1.0), (0.4, 2.2, 4.0))
    softbox(1.6, 0.4, 6.0, (1.0, 0.9, 0.75), (1.2, -2.8, -0.5))
    for x, y, z in [(-1.5, -3.5, 1.0), (2.0, -3.0, 3.0), (0.2, 3.0, 0.2), (-3.0, 0.4, 0.3), (1.0, 1.0, 5.0)]:
        softbox(0.22, 0.22, 40.0, (1, 1, 1), (x, y, z))


def setup():
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    prefs = bpy.context.preferences.addons['cycles'].preferences
    prefs.compute_device_type = 'METAL'
    prefs.get_devices()
    for d in prefs.devices:
        d.use = True
    c = sc.cycles
    c.device, c.samples, c.use_denoising = 'GPU', SAMPLES, True
    c.max_bounces = c.transmission_bounces = 32
    c.glossy_bounces = 16
    c.sample_clamp_indirect = 12
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = RES
    sc.render.image_settings.color_mode = 'RGBA'
    sc.view_settings.view_transform = 'Standard'
    cam = bpy.data.cameras.new('c')
    cam.type, cam.lens = 'PERSP', 135
    ob = bpy.data.objects.new('c', cam)
    sc.collection.objects.link(ob)
    sc.camera = ob
    return ob


def triangles(bm, turn, shard=0.0, inner=None):
    """(x, y, z, nx, ny, nz, shard, inner) per corner, flat shaded, with y up."""
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.normal_update()
    up = lambda v: (v.x, v.z, -v.y)
    out = []
    for f in bm.faces:
        n = up(turn @ f.normal)
        cut = float(f[inner]) if inner is not None else 0.0
        for v in f.verts:
            out.append((*up(turn @ v.co), *n, shard, cut))
    return out


def shatter(base, count=26, seed=11):
    """The stone as pieces that fit back together: each is the part of it nearest one seed."""
    rng = random.Random(seed)
    lo = Vector([min(v.co[i] for v in base.verts) for i in range(3)])
    hi = Vector([max(v.co[i] for v in base.verts) for i in range(3)])
    middle, half = (lo + hi) / 2, (hi - lo) / 2
    seeds = []
    while len(seeds) < count:
        p = Vector([rng.uniform(-1, 1) for _ in range(3)])
        if p.length < 0.92:
            seeds.append(middle + Vector([p[i] * half[i] for i in range(3)]))
    parts = []
    for i, here in enumerate(seeds):
        bm = base.copy()
        inner = bm.faces.layers.int.new('inner')
        for j, there in enumerate(seeds):
            if i == j or not bm.faces:
                continue
            cut = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(here + there) / 2,
                                         plane_no=(there - here).normalized(), clear_outer=True)
            edges = [e for e in cut['geom_cut'] if isinstance(e, bmesh.types.BMEdge) and e.is_valid]
            if edges:
                for f in bmesh.ops.edgenet_fill(bm, edges=edges)['faces']:
                    f[inner] = 1
        if bm.faces:
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            parts.append((bm, inner))
    return parts


def export_mesh(piece):
    ob = PIECES[piece]()
    turn = Matrix.Rotation(math.radians(-8 if piece == 'n' else 0), 3, 'Z')
    base = bmesh.new()
    base.from_mesh(ob.data)
    shards = []
    if piece == 'x':
        for index, (bm, inner) in enumerate(shatter(base)):
            centre = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
            shards.append(((centre.x, centre.z, -centre.y), triangles(bm, turn, float(index), inner)))
    bev = ob.modifiers.new('bevel', 'BEVEL')
    bev.width, bev.segments, bev.limit_method, bev.angle_limit = 0.016, 1, 'ANGLE', math.radians(12)
    whole = bmesh.new()
    whole.from_object(ob, bpy.context.evaluated_depsgraph_get())
    for name, corners, centres in [(piece, triangles(whole, turn), [])] + (
            [(piece + '-shards', [c for _, part in shards for c in part], [c for c, _ in shards])] if shards else []):
        with open(f'{OUT}/{name}.mesh', 'wb') as f:
            f.write(struct.pack('<II', len(corners), len(centres)))
            for c in centres:
                f.write(struct.pack('<3f', *c))
            f.write(b''.join(struct.pack('<8f', *c) for c in corners))
        print('DONE mesh', name, len(corners) // 3, 'triangles', len(centres), 'shards')


# MARK: The icons of the Train screen

def cut(outline, depth=0.30, rim=0.08, spacing=0.34, seed=5, name='cut'):
    """Any flat shape (x, z) as a cut stone: both faces rise from the rim in facets."""
    rng = random.Random(seed)
    edge = [Vector(p) for p in outline]
    n = len(edge)

    def near(p):
        best = 9.0
        for a, b in zip(edge, edge[1:] + edge[:1]):
            ab = b - a
            t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
            best = min(best, (p - a - ab * t).length)
        return best

    def inside(p):
        hit = False
        for a, b in zip(edge, edge[1:] + edge[:1]):
            if (a.y > p.y) != (b.y > p.y) and p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y):
                hit = not hit
        return hit

    lo = Vector((min(v.x for v in edge), min(v.y for v in edge)))
    hi = Vector((max(v.x for v in edge), max(v.y for v in edge)))
    points = []
    row, y = 0, lo.y + spacing / 2
    while y < hi.y:
        x = lo.x + spacing / 2 + (row % 2) * spacing / 2
        while x < hi.x:
            p = Vector((x + rng.uniform(-.2, .2) * spacing, y + rng.uniform(-.2, .2) * spacing))
            if inside(p) and near(p) > spacing * 0.28:
                points.append(p)
            x += spacing
        y += spacing * 0.86
        row += 1
    verts, _, faces, orig, _, _ = delaunay_2d_cdt(edge + points, [], [list(range(n))], 1, 1e-6)
    deep = [rim if not o or o[0] < n else rim + (depth - rim) * min(1.0, near(verts[i]) / (spacing * 1.1)) * rng.uniform(.8, 1.15)
            for i, o in enumerate(orig)]
    bm = bmesh.new()
    front = [bm.verts.new((v.x, -d, v.y)) for v, d in zip(verts, deep)]
    back = [bm.verts.new((v.x, d, v.y)) for v, d in zip(verts, deep)]
    edges = {}
    for f in faces:
        bm.faces.new([front[i] for i in f])
        bm.faces.new([back[i] for i in reversed(f)])
        for e in zip(f, f[1:] + f[:1]):
            edges[e] = edges.get(e, 0) + 1
    for i, j in [e for e in edges if (e[1], e[0]) not in edges]:
        bm.faces.new((front[j], front[i], back[i], back[j]))
    return obj_from(bm, name)


def arc(cx, cz, r, a0, a1, steps):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / steps)), cz + r * math.sin(math.radians(a0 + (a1 - a0) * i / steps)))
            for i in range(steps + 1)]


def dress(ob, material, turn=0.0, tip=0.0, at=(0, 0, 0)):
    ob.data.materials.clear()
    ob.data.materials.append(any_material(material, 1))
    ob.rotation_euler = (math.radians(tip), 0, math.radians(turn))
    ob.location = at
    return ob


def icon_puzzle(m):
    knob = lambda cx, cz, a0, a1: arc(cx, cz, 0.30, a0, a1, 7)
    outline = ([(-0.8, -0.8), (-0.19, -0.8)] + knob(0.0, -0.57, 232, -52)[1:-1] + [(0.19, -0.8), (0.8, -0.8), (0.8, -0.2)]
               + knob(1.02, 0.0, 232, 488) + [(0.8, 0.2), (0.8, 0.8), (0.2, 0.8)] + knob(0.0, 1.02, -38, 218)
               + [(-0.2, 0.8), (-0.8, 0.8), (-0.8, 0.19)] + knob(-0.57, 0.0, 142, -142)[1:-1] + [(-0.8, -0.19)])
    dress(cut(outline, 0.34), m, turn=-14)


def icon_hourglass(m):
    dress(lathe([(0.62, -0.78), (0.58, -0.62), (0.34, -0.30), (0.11, -0.04), (0.11, 0.04), (0.34, 0.30), (0.58, 0.62), (0.62, 0.78)], sides=9, twist=0.5), m)
    for z in (-0.92, 0.92):
        dress(lathe([(0.66, -0.10), (0.78, -0.04), (0.78, 0.04), (0.66, 0.10)], sides=12), 'gold', at=(0, 0, z))
    for k in range(3):
        a = math.radians(30 + 120 * k)
        dress(lathe([(0.055, -0.9), (0.055, 0.9)], sides=6), 'gold', at=(0.70 * math.cos(a), 0.70 * math.sin(a), 0))


def icon_book(m):
    def slab(sx, sy, sz, loc, material):
        b = box(sx, sy, sz, (0, 0, 0))
        b.data.transform(Matrix.Translation(loc))
        bev = b.modifiers.new('bevel', 'BEVEL')
        bev.width, bev.segments = 0.045, 1
        b.data.materials.append(any_material(material, 1))
        b.rotation_euler = (0, 0, math.radians(26))
    for y in (-0.27, 0.27):
        slab(1.46, 0.12, 1.98, (0, y, 0), m)
    slab(0.14, 0.62, 1.98, (-0.70, 0, 0), m)
    slab(1.30, 0.40, 1.84, (0.04, 0, 0), 'porcelain')
    for z in (-0.62, 0.62):
        slab(0.20, 0.70, 0.12, (-0.70, 0, z), 'gold')
    slab(0.16, 0.05, 0.72, (0.30, -0.02, -1.08), 'gold')
    stone_ = lathe([(0.02, -0.09), (0.34, 0.0), (0.22, 0.12), (0.0, 0.14)], sides=8)
    stone_.data.transform(Matrix.Rotation(math.radians(90), 4, 'X'))
    stone_.data.transform(Matrix.Translation((0.04, -0.36, 0.05)))
    stone_.data.materials.append(any_material('topaz', 1))
    stone_.rotation_euler = (0, 0, math.radians(26))


def icon_openings(m):
    nodes = [(0.0, -0.78, 0.30), (0.0, 0.05, 0.24), (-0.72, 0.70, 0.32), (0.72, 0.70, 0.32), (0.0, 0.98, 0.22)]
    for i, j in [(0, 1), (1, 2), (1, 3), (1, 4)]:
        a, b = Vector((nodes[i][0], 0, nodes[i][1])), Vector((nodes[j][0], 0, nodes[j][1]))
        d = b - a
        rod = lathe([(0.075, 0), (0.075, d.length)], sides=6)
        rod.data.materials.append(any_material('gold', 1))
        rod.location = a
        rod.rotation_mode = 'QUATERNION'
        rod.rotation_quaternion = d.to_track_quat('Z', 'Y')
    for x, z, r in nodes:
        dress(gemball(r, 0), m, at=(x, 0, z))


def icon_board(m):
    for x in range(3):
        for z in range(3):
            lit = (x, z) == (2, 2)
            b = box(0.58, 0.58 if lit else 0.30, 0.58, ((x - 1) * 0.62, -0.36 if lit else 0, (z - 1) * 0.62))
            bev = b.modifiers.new('bevel', 'BEVEL')
            bev.width, bev.segments = 0.09, 1
            b.data.materials.append(any_material(m if lit else ('pearl' if (x + z) % 2 else 'onyx'), 1))


def icon_target(m):
    for major, minor, mat in [(0.95, 0.14, m), (0.55, 0.13, 'diamond')]:
        bpy.ops.mesh.primitive_torus_add(major_segments=14, minor_segments=6, major_radius=major, minor_radius=minor, rotation=(math.pi / 2, 0, 0))
        bpy.context.object.data.materials.append(any_material(mat, 1))
    dress(gemball(0.24, 0), m)
    shaft = lathe([(0.05, 0), (0.05, 1.45)], sides=6)
    shaft.data.materials.append(any_material('gold', 1))
    tail = Vector((0.75, -0.95, 0.80))
    shaft.location = Vector((0.05, -0.1, 0.05))
    shaft.rotation_mode = 'QUATERNION'
    shaft.rotation_quaternion = tail.to_track_quat('Z', 'Y')
    flight = lathe([(0.0, 0), (0.17, 0.10), (0.06, 0.42)], sides=4)
    flight.data.materials.append(any_material('gold', 1))
    flight.location = shaft.location + tail.normalized() * 1.12
    flight.rotation_mode = 'QUATERNION'
    flight.rotation_quaternion = shaft.rotation_quaternion


def icon_headphones(m):
    band = arc(0, 0.02, 1.0, 0, 180, 18) + arc(0, 0.02, 0.76, 180, 0, 14)
    dress(cut(band, 0.15, 0.09, 0.22), 'gold')
    for side in (-1, 1):
        cx = 0.88 * side
        cup = [(cx - 0.25, -0.58), (cx - 0.12, -0.70), (cx + 0.12, -0.70), (cx + 0.25, -0.58),
               (cx + 0.25, 0.10), (cx + 0.12, 0.22), (cx - 0.12, 0.22), (cx - 0.25, 0.10)]
        dress(cut(cup, 0.36, 0.12, 0.27, seed=7 + side), m)


def icon_trophy(m):
    dress(lathe([(0.16, 0.0), (0.34, 0.12), (0.56, 0.42), (0.68, 0.82), (0.72, 1.18), (0.66, 1.20)], sides=11, twist=0.5), m, at=(0, 0, -0.30))
    dress(lathe([(0.50, -1.0), (0.54, -0.84), (0.20, -0.72), (0.13, -0.40), (0.20, -0.28)], sides=11), 'gold')
    for side in (-1, 1):
        handle = arc(0.66 * side, 0.40, 0.40, -95, 95, 10) if side > 0 else arc(0.66 * side, 0.40, 0.40, 85, 275, 10)
        inner = arc(0.66 * side, 0.40, 0.26, 95, -95, 8) if side > 0 else arc(0.66 * side, 0.40, 0.26, 275, 85, 8)
        dress(cut(handle + inner, 0.09, 0.06, 0.2), 'gold')


def icon_players(m):
    for mat, at, turn in [('diamond', (-0.52, -0.2, -1.0), 0), ('ruby', (0.52, 0.35, -0.80), 20)]:
        dress(pawn(), mat, turn=turn, at=at)


def icon_bolt(m):
    outline = [(0.12, 1.15), (-0.72, -0.10), (-0.14, -0.08), (-0.30, -1.15), (0.74, 0.28), (0.10, 0.24), (0.50, 1.15)]
    dress(cut(outline, 0.34, 0.07, 0.30), m, turn=-14)


ICONS = {'puzzle': icon_puzzle, 'hourglass': icon_hourglass, 'book': icon_book, 'openings': icon_openings,
         'board': icon_board, 'target': icon_target, 'headphones': icon_headphones, 'trophy': icon_trophy,
         'players': icon_players, 'bolt': icon_bolt}


def render_icon(name, material, cam):
    studio()
    ICONS[name](material)
    bpy.context.view_layer.update()
    corners = [o.matrix_world @ Vector(c) for o in bpy.context.scene.collection.all_objects
               if o.type == 'MESH' and o.visible_camera for c in o.bound_box]
    lo = Vector([min(c[i] for c in corners) for i in range(3)])
    hi = Vector([max(c[i] for c in corners) for i in range(3)])
    target = (lo + hi) / 2
    radius = max(hi.x - lo.x, hi.z - lo.z) * 0.56
    e, a = math.radians(16), math.radians(-18)
    dist = radius / math.tan(cam.data.angle / 2) * 1.06
    cam.location = target + Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))) * dist
    cam.rotation_euler = (target - cam.location).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.scene.render.filepath = f'{OUT}/icon-{name}.png'
    bpy.ops.render.render(write_still=True)
    print('DONE icon', name)


for kind, name in JOBS:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    cam = setup()
    if kind == 'mesh':
        export_mesh(name)
        continue
    if kind == 'icon':
        icon, material = name.split('-')
        render_icon(icon, material, cam)
        continue
    if kind == 'stone':
        studio()
        stone(name)
        top_camera(2.12, RES)
        bpy.context.scene.render.filepath = f'{OUT}/stone-{name}.png'
        bpy.ops.render.render(write_still=True)
        print('DONE stone', name)
        continue
    if kind == 'cluster':
        studio()
        colour, state = name.split('-')
        cluster(colour, state)
        target, dist, e = Vector((0, 0, 0.88)), 11.0, math.radians(20)
        cam.location = target + Vector((0, -math.cos(e) * dist, math.sin(e) * dist))
        cam.rotation_euler = (target - cam.location).to_track_quat('-Z', 'Y').to_euler()
        bpy.context.scene.render.filepath = f'{OUT}/cluster-{name}.png'
        bpy.ops.render.render(write_still=True)
        print('DONE cluster', name)
        continue
    if kind == 'tiles':
        w = bpy.data.worlds.new('even')
        bpy.context.scene.world = w
        w.use_nodes = True
        w.node_tree.nodes['Background'].inputs['Color'].default_value = (0.75, 0.76, 0.82, 1)
        sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
        sun.data.energy, sun.data.angle, sun.rotation_euler = 1.6, 0.4, (math.radians(-35), math.radians(-40), 0)
        bpy.context.collection.objects.link(sun)
        tiles(name)
        top_camera(8.0, RES)
        bpy.context.scene.render.film_transparent = False
        bpy.context.scene.render.filepath = f'{OUT}/board-{name}.png'
        bpy.ops.render.render(write_still=True)
        print('DONE tiles', name)
        continue
    piece, gem = kind, name
    SMOOTH = gem in SMOOTH_SETS
    BOARDCUT = '--board' in argv
    calm_studio() if SMOOTH else studio()
    if BOARDCUT:
        # A hard light from behind draws every silhouette against whatever square it stands on.
        softbox(0.5, 3.0, 11.0, (0.85, 0.92, 1.0), (2.2, 2.8, 2.4))
        softbox(0.4, 3.0, 7.0, (1.0, 0.95, 0.90), (-2.6, 2.4, 2.0))
    ob = PIECES[piece]()
    bev = ob.modifiers.new('bevel', 'BEVEL')
    bev.width, bev.segments, bev.limit_method, bev.angle_limit = 0.016, 3 if SMOOTH else 1, 'ANGLE', math.radians(25 if SMOOTH else 12)
    ob.data.materials.clear()
    ob.data.materials.append(any_material(gem, 'pnbrqkx'.index(piece) + 1))
    wide = opt('--wide', 1.0)
    # On the board the small pieces are drawn up so they don't vanish into their squares.
    tall = {'p': 1.17, 'n': 1.13, 'b': 1.04, 'r': 1.14, 'q': 1.0, 'k': 1.0}[piece] if BOARDCUT else 1.0
    ob.scale = (wide * (1 + (tall - 1) * 0.5), wide * (1 + (tall - 1) * 0.5), tall)
    for p in ob.data.polygons:
        p.use_smooth = SMOOTH
    if SMOOTH:
        ob.data.set_sharp_from_angle(angle=math.radians(40))
    ob.rotation_euler.z = math.radians(AZ if piece != 'n' else AZ * 0.5 - 8)
    # One framing for every piece (tallest is 2.7), so their sizes stay true to each other.
    target, dist, e = Vector((0, 0, 1.36)), 11.4, math.radians(ELEV)
    if BOARDCUT:   # wider, deeper bases seen from higher need more room under them
        target, dist = Vector((0, 0, 1.28)), 12.6
    cam.location = target + Vector((0, -math.cos(e) * dist, math.sin(e) * dist))
    cam.rotation_euler = (target - cam.location).to_track_quat('-Z', 'Y').to_euler()
    sway, base_z = opt('--sway', 0), ob.rotation_euler.z
    for i in range(max(sway, 1)):
        ob.rotation_euler.z = base_z + math.radians(opt('--amp', 30.0)) * math.sin(math.tau * i / max(sway, 1))
        bpy.context.scene.render.filepath = f'{OUT}/{piece}-{gem}' + (f'-{i:02d}' if sway else '') + '.png'
        bpy.ops.render.render(write_still=True)
    print('DONE', piece, gem)
