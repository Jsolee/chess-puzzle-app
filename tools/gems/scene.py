"""The cave the stones live in: a crag to stand on, mist, a shaft of light, rubble adrift.
Blender -b -P scene.py -- <out.png> <r,g,b of the stone's glow> [--res 1206] [--samples 128]
Prints PLINTH x y: where the foot of a stone goes, as fractions of the picture from its top left.
"""
import math
import random
import sys

import bpy
import bmesh
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector, noise

argv = sys.argv[sys.argv.index('--') + 1:]
OUT, GLOW = argv[0], tuple(float(v) for v in argv[1].split(','))
opt = lambda k, d: type(d)(argv[argv.index(k) + 1]) if k in argv else d
RES, SAMPLES = opt('--res', 1206), opt('--samples', 128)

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
random.seed(11)


def material(name, base, rough, bump=0.0, bump_scale=6.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    pr = nt.nodes['Principled BSDF']
    pr.inputs['Base Color'].default_value = (*base, 1)
    pr.inputs['Roughness'].default_value = rough
    if bump:
        tc, n, b = nt.nodes.new('ShaderNodeTexCoord'), nt.nodes.new('ShaderNodeTexNoise'), nt.nodes.new('ShaderNodeBump')
        n.inputs['Scale'].default_value, n.inputs['Detail'].default_value = bump_scale, 12.0
        n.inputs['Roughness'].default_value = 0.68
        b.inputs['Strength'].default_value, b.inputs['Distance'].default_value = bump, 0.12
        nt.links.new(tc.outputs['Object'], n.inputs['Vector'])
        nt.links.new(n.outputs['Fac'], b.inputs['Height'])
        nt.links.new(b.outputs['Normal'], pr.inputs['Normal'])
    return m


ROCK = material('rock', (0.052, 0.053, 0.058), 0.46, 0.9, 5.0)


def rock(name, size, loc, seed, top=None, rough=0.34, sub=6):
    """A crag: a ball pushed about by cell noise (the broken faces) and fine noise, its top cut flat if asked."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    off = Vector((seed * 1.7, seed * 3.1, seed * 0.9))
    for v in bm.verts:
        n = v.co.normalized()
        cells = noise.voronoi(n * 1.9 + off)[0]
        crag = (cells[1] - cells[0]) * rough * 1.4 + noise.fractal(n * 2.6 + off, 0.9, 2.1, 5) * rough * 0.55
        v.co = n * (1.0 + crag - rough * 0.35)
        v.co.x *= size[0]
        v.co.y *= size[1]
        v.co.z *= size[2]
        if top is not None and v.co.z > top:
            v.co.z = top + (v.co.z - top) * 0.06
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    sc.collection.objects.link(ob)
    ob.location = loc
    ob.data.materials.append(ROCK)
    return ob


# The plinth and the cliff behind it.
rock('plinth', (1.25, 1.05, 1.05), (0, 0, -0.72), 2, top=0.66, rough=0.30)
rock('foot', (2.2, 1.5, 0.9), (0.25, 0.4, -1.75), 5, rough=0.42)
rock('left', (1.5, 1.3, 2.9), (-3.3, 3.2, -0.2), 8, rough=0.50)
rock('right', (1.7, 1.3, 3.6), (3.5, 4.0, 0.2), 13, rough=0.50)
rock('back', (3.6, 1.2, 1.7), (0.4, 6.0, -1.0), 21, rough=0.46)
# Rubble adrift, near and far, so the lens has something to blur.
for i, (x, y, z, s) in enumerate([(-1.75, -1.6, 2.6, 0.11), (1.9, -0.8, 1.5, 0.16), (-2.3, 1.4, 1.2, 0.22),
                                  (2.4, 2.2, 3.2, 0.19), (-1.2, 2.6, 3.7, 0.12), (1.35, -2.4, 0.25, 0.07),
                                  (-1.55, -2.2, 0.7, 0.055), (1.5, 1.0, 3.55, 0.08)]):
    ob = rock(f'pebble{i}', (s, s * 0.8, s * 0.7), (x, y, z), 30 + i, rough=0.45, sub=4)
    ob.rotation_euler = (random.random() * 6, random.random() * 6, random.random() * 6)

w = bpy.data.worlds.new('black')
sc.world = w
w.use_nodes = True
w.node_tree.nodes['Background'].inputs['Color'].default_value = (0, 0, 0, 1)


def light(kind, energy, colour, loc, aim=(0, 0, 0.6), size=1.0, **more):
    data = bpy.data.lights.new(kind, kind)
    data.energy, data.color = energy, colour
    if kind == 'AREA':
        data.size = size
    for k, v in more.items():
        setattr(data, k, v)
    ob = bpy.data.objects.new(kind, data)
    sc.collection.objects.link(ob)
    ob.location = loc
    ob.rotation_euler = (Vector(aim) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    return ob


light('SPOT', 3200, (0.82, 0.89, 1.0), (-1.1, 0.7, 6.2), spot_size=math.radians(27), spot_blend=0.9, shadow_soft_size=0.18)
light('AREA', 130, (0.55, 0.70, 1.0), (3.6, 2.0, 2.2), size=1.2)
light('AREA', 55, (0.80, 0.86, 1.0), (-3.4, -2.6, 1.8), size=2.0)
light('AREA', 120, (0.50, 0.64, 0.95), (0.0, 4.4, 3.4), aim=(0, 5.5, -0.5), size=2.5)
# The stone's own light pooling on the crag.
light('POINT', 75, GLOW, (0, -0.3, 0.75), shadow_soft_size=0.3)

# Mist: thin everywhere, so the shaft shows and the cliff recedes.
bpy.ops.mesh.primitive_cube_add(size=18, location=(0, 3, 1))
mist = bpy.context.object
vm = bpy.data.materials.new('mist')
vm.use_nodes = True
nt = vm.node_tree
nt.nodes.remove(nt.nodes['Principled BSDF'])
vol = nt.nodes.new('ShaderNodeVolumePrincipled')
vol.inputs['Color'].default_value = (0.66, 0.72, 0.82, 1)
vol.inputs['Density'].default_value = 0.017
vol.inputs['Anisotropy'].default_value = 0.55
nt.links.new(vol.outputs[0], nt.nodes['Material Output'].inputs['Volume'])
mist.data.materials.append(vm)

cam = bpy.data.cameras.new('c')
cam.lens = 62
cam.dof.use_dof, cam.dof.aperture_fstop, cam.dof.focus_distance = True, 0.55, 8.4
co = bpy.data.objects.new('c', cam)
sc.collection.objects.link(co)
sc.camera = co
target, dist, e = Vector((0, 0, 1.25)), 8.5, math.radians(9)
co.location = target + Vector((0, -math.cos(e) * dist, math.sin(e) * dist))
co.rotation_euler = (target - co.location).to_track_quat('-Z', 'Y').to_euler()

sc.render.engine = 'CYCLES'
prefs = bpy.context.preferences.addons['cycles'].preferences
prefs.compute_device_type = 'METAL'
prefs.get_devices()
for d in prefs.devices:
    d.use = True
sc.cycles.device, sc.cycles.samples, sc.cycles.use_denoising = 'GPU', SAMPLES, True
sc.cycles.volume_bounces = 1
sc.render.resolution_x, sc.render.resolution_y = RES, round(RES * 1.16)
sc.view_settings.view_transform = 'AgX'
sc.view_settings.look = 'AgX - Medium High Contrast'
bpy.context.view_layer.update()
at = world_to_camera_view(sc, co, Vector((0, -0.2, -0.72 + 0.66)))
print('PLINTH', round(at.x, 4), round(1 - at.y, 4))
sc.render.filepath = OUT
bpy.ops.render.render(write_still=True)
