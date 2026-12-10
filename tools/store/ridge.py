"""The ground of the store panorama: a rock range whose crest is a real game's evaluation graph.
Blender -b -P ridge.py -- <graph.json> <out dir> [--scale 1.0] [--samples 96]
Writes back.png and front.png (transparent), W x H pixels of the whole panorama.
"""
import json
import math
import sys

import bmesh
import bpy
from mathutils import Vector, noise

argv = sys.argv[sys.argv.index('--') + 1:]
GRAPH, OUT = json.load(open(argv[0]))['graph'], argv[1]
opt = lambda k, d: type(d)(argv[argv.index(k) + 1]) if k in argv else d
SCALE, SAMPLES = opt('--scale', 1.0), opt('--samples', 96)
W, H, PANEL = 12060, 2622, 1206
TOP, SPAN = 2250, 1100                       # crest y (px, from the top) = TOP - win% * SPAN / 100
TONES = [(0.08, 0.92, 0.45), (0.08, 0.92, 0.45), (1.0, 0.05, 0.16), (0.08, 0.28, 1.0), (0.10, 0.70, 0.95),
         (0.50, 0.15, 0.95), (1.0, 0.05, 0.16), (0.08, 0.92, 0.45), (1.0, 0.55, 0.08), (0.08, 0.92, 0.45)]


def crest_px(x):
    """The graph at pixel x, Catmull-Rom between plies. Shared with compose.py."""
    t = (x + 100) / (W + 200) * (len(GRAPH) - 1)
    i = max(0, min(len(GRAPH) - 2, int(t)))
    u = min(1.0, max(0.0, t - i))
    p0, p1 = GRAPH[max(0, i - 1)], GRAPH[i]
    p2, p3 = GRAPH[i + 1], GRAPH[min(len(GRAPH) - 1, i + 2)]
    v = 0.5 * (2 * p1 + (p2 - p0) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (3 * p1 - p0 - 3 * p2 + p3) * u ** 3)
    return TOP - v * SPAN / 100


bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene


def material(name, base, rough, bump, bump_scale):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    pr = nt.nodes['Principled BSDF']
    pr.inputs['Base Color'].default_value = (*base, 1)
    pr.inputs['Roughness'].default_value = rough
    tc, n, b = nt.nodes.new('ShaderNodeTexCoord'), nt.nodes.new('ShaderNodeTexNoise'), nt.nodes.new('ShaderNodeBump')
    n.inputs['Scale'].default_value, n.inputs['Detail'].default_value = bump_scale, 12.0
    n.inputs['Roughness'].default_value = 0.68
    b.inputs['Strength'].default_value, b.inputs['Distance'].default_value = bump, 0.14
    nt.links.new(tc.outputs['Object'], n.inputs['Vector'])
    nt.links.new(n.outputs['Fac'], b.inputs['Height'])
    nt.links.new(b.outputs['Normal'], pr.inputs['Normal'])
    return m


def wall(name, top_of, depth, seed, mat, facets, jag, step=0.07, rows=150):
    """A cliff face from below the picture up to top_of(x): broken into facets, leaning back towards the crest."""
    cols = int((W / 100 + 4) / step) + 1
    bm = bmesh.new()
    grid = []
    off = Vector((seed * 3.7, seed * 1.3, seed * 2.9))
    for c in range(cols):
        x = -2 + c * step
        top = top_of(x) + noise.fractal(Vector((x * 0.9, seed, 0.3)), 0.8, 2.0, 5) * jag
        column = []
        for r in range(rows + 1):
            k = r / rows
            z = -1 + (top + 1) * k
            p = Vector((x * 0.42, z * 0.55, 0)) + off
            cells = noise.voronoi(p)[0]
            deep = (cells[1] - cells[0]) * facets + noise.fractal(p * 2.3, 0.9, 2.1, 5) * facets * 0.45
            lean = max(0.0, k - 0.86) / 0.14
            column.append(bm.verts.new((x, depth - deep + lean * lean * 1.6, z)))
        grid.append(column)
    for c in range(cols - 1):
        for r in range(rows):
            bm.faces.new((grid[c][r], grid[c + 1][r], grid[c + 1][r + 1], grid[c][r + 1]))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    sc.collection.objects.link(ob)
    ob.data.materials.append(mat)
    return ob


def crest(x):
    return (H - crest_px(x * 100)) / 100


def behind(x):
    smooth = sum(crest(x + d) for d in (-3.5, -1.7, 0, 1.7, 3.5)) / 5
    return smooth * 0.82 + 5.2 + noise.fractal(Vector((x * 0.16, 7.1, 0)), 0.7, 2.0, 4) * 3.2


front = wall('front', lambda x: crest(x) - 0.12, 0.0, 3, material('rock', (0.060, 0.062, 0.072), 0.44, 1.0, 2.6), 1.5, 0.16)
back = wall('back', behind, 8.0, 11, material('far', (0.030, 0.034, 0.048), 0.60, 0.8, 1.6), 2.2, 0.7, 0.11, 110)


def light(kind, energy, colour, loc, aim, **more):
    data = bpy.data.lights.new(kind, kind)
    data.energy, data.color = energy, colour
    for k, v in more.items():
        setattr(data, k, v)
    ob = bpy.data.objects.new(kind, data)
    sc.collection.objects.link(ob)
    ob.location = loc
    ob.rotation_euler = (Vector(aim) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()


# A cool key from the upper left, a rim from behind that draws the crest, and each panel's own colour pooling.
light('SUN', 1.5, (0.74, 0.82, 1.0), (-8, -9, 12), (0, 0, 0), angle=math.radians(3))
light('SUN', 2.6, (0.55, 0.68, 1.0), (3, 10, 9), (0, 0, 0), angle=math.radians(2))
for i, tone in enumerate(TONES):
    x = (i + 0.5) * PANEL / 100
    light('POINT', 1050, tone, (x, -3.0, crest(x) - 0.6), (x, 0, crest(x)), shadow_soft_size=0.7)
    light('POINT', 620, tone, (x + 3.5, 5.0, crest(x) + 2.6), (x, 8, crest(x)), shadow_soft_size=1.0)

world = bpy.data.worlds.new('w')
sc.world = world
world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.004, 0.005, 0.010, 1)

cam = bpy.data.cameras.new('c')
cam.type, cam.ortho_scale = 'ORTHO', W / 100
co = bpy.data.objects.new('c', cam)
sc.collection.objects.link(co)
sc.camera = co
co.location, co.rotation_euler = (W / 200, -60, H / 200), (math.radians(90), 0, 0)

sc.render.engine = 'CYCLES'
prefs = bpy.context.preferences.addons['cycles'].preferences
prefs.compute_device_type = 'METAL'
prefs.get_devices()
for d in prefs.devices:
    d.use = True
sc.cycles.device, sc.cycles.samples, sc.cycles.use_denoising = 'GPU', SAMPLES, True
sc.render.resolution_x, sc.render.resolution_y = round(W * SCALE), round(H * SCALE)
sc.render.film_transparent = True
sc.render.image_settings.color_mode = 'RGBA'
sc.view_settings.view_transform = 'AgX'
sc.view_settings.look = 'AgX - Medium High Contrast'
for name, hide in (('back', front), ('front', back)):
    front.hide_render = back.hide_render = False
    hide.hide_render = True
    sc.render.filepath = f'{OUT}/{name}.png'
    bpy.ops.render.render(write_still=True)
