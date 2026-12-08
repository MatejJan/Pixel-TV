"""Builds an 80s TV scene in Blender and renders it as a Pixel TV background.

Run headless:
    blender --background --factory-startup --python render_80s_tv.py -- <out path without extension> [--samples N] [--blend file.blend]

Writes <out>.png (16:9, 2560x1440, transparent where the picture tube is) and <out>.json
with the screen rectangle measured by projecting the tube's corners through the camera,
so the JSON always matches the render.
"""
import json
import math
import sys

import bmesh
import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else "/tmp/80sTV"
SAMPLES = int(argv[argv.index("--samples") + 1]) if "--samples" in argv else 128
BLEND = argv[argv.index("--blend") + 1] if "--blend" in argv else None

W, H = 2560, 1440

# TV dimensions in metres (a ~20" set).
CAB_W, CAB_H, CAB_D = 0.72, 0.52, 0.46
CAB_Z = 0.08 + CAB_H / 2                      # cabinet centre height (sits on feet)
FRONT_Y = -CAB_D / 2                          # camera looks along +Y at the front face
SCREEN_W, SCREEN_H = 0.40, 0.30               # 4:3 tube
SCREEN_R = 0.03                               # tube corner radius
SCREEN_X = -0.085                             # screen sits left, controls on the right
PANEL_X = 0.255


# ---------------------------------------------------------------- helpers

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, color=(0.5, 0.5, 0.5), roughness=0.5, metallic=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


def wood_material(name, light, dark, scale=6.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.45
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (1.0, 1.0, 14.0)
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 3.0
    noise.inputs["Detail"].default_value = 6.0
    wave = nt.nodes.new("ShaderNodeTexWave")
    wave.wave_type = "BANDS"
    wave.bands_direction = "Z"
    wave.inputs["Scale"].default_value = scale
    wave.inputs["Distortion"].default_value = 6.0
    wave.inputs["Detail"].default_value = 3.0
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (*dark, 1)
    ramp.color_ramp.elements[1].color = (*light, 1)
    nt.links.new(coord.outputs["Object"], mapping.inputs["Vector"])
    nt.links.new(mapping.outputs["Vector"], wave.inputs["Vector"])
    nt.links.new(wave.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.08
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def holdout_material():
    mat = bpy.data.materials.new("Tube (holdout)")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    hold = nt.nodes.new("ShaderNodeHoldout")
    nt.links.new(hold.outputs["Holdout"], out.inputs["Surface"])
    return mat


def box(name, size, location, mat, bevel=0.0, segments=4):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0:
        mod = obj.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = segments
        mod.limit_method = "ANGLE"
    obj.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    return obj


def rounded_rect_prism(name, width, height, depth, radius, location, mat=None):
    """A box whose four edges along Y are rounded: a rounded rectangle seen from the front."""
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = (width, depth, height)
    bpy.ops.object.transform_apply(scale=True)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    edges = [e for e in bm.edges if abs((e.verts[0].co - e.verts[1].co).normalized().y) > 0.99]
    bmesh.ops.bevel(bm, geom=edges, offset=radius, segments=10, affect="EDGES", profile=0.5)
    bm.to_mesh(obj.data)
    bm.free()
    if mat:
        obj.data.materials.append(mat)
    return obj


def cut(target, cutter):
    mod = target.modifiers.new("Cut", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.object = cutter
    mod.solver = "EXACT"
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(cutter, do_unlink=True)


def cylinder(name, radius, depth, location, mat, rotation=(math.pi / 2, 0, 0), vertices=48):
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=depth, location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.name = name
    obj.data.materials.append(mat)
    bpy.ops.object.shade_smooth()
    return obj


# ---------------------------------------------------------------- scene

def build():
    wood = wood_material("Walnut veneer", (0.30, 0.15, 0.06), (0.12, 0.05, 0.02))
    side_wood = wood_material("Sideboard", (0.20, 0.10, 0.05), (0.07, 0.035, 0.02), scale=3.0)
    plastic = material("Black plastic", (0.025, 0.024, 0.023), roughness=0.35)
    plastic_grey = material("Grey plastic", (0.06, 0.058, 0.055), roughness=0.5)
    chrome = material("Brushed trim", (0.75, 0.74, 0.70), roughness=0.25, metallic=1.0)
    knob_mat = material("Knob", (0.55, 0.54, 0.50), roughness=0.3, metallic=0.6)
    button_mat = material("Buttons", (0.45, 0.44, 0.40), roughness=0.4)
    led = material("LED", (1.0, 0.05, 0.02), roughness=0.3)
    led.node_tree.nodes["Principled BSDF"].inputs["Emission Color"].default_value = (1.0, 0.05, 0.02, 1)
    led.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 8.0
    wall_mat = material("Wallpaper", (0.20, 0.14, 0.09), roughness=0.9)
    tube = holdout_material()

    # Cabinet with the front opening cut out.
    cab = box("Cabinet", (CAB_W, CAB_D, CAB_H), (0, 0, CAB_Z), wood, bevel=0.018)
    bpy.context.view_layer.objects.active = cab
    bpy.ops.object.modifier_apply(modifier="Bevel")
    opening = rounded_rect_prism("Opening", CAB_W - 0.06, CAB_H - 0.06, 0.04, 0.02, (0, FRONT_Y, CAB_Z))
    cut(cab, opening)

    # Black front panel around the tube, inset into the cabinet.
    front = rounded_rect_prism("Front", CAB_W - 0.06, CAB_H - 0.06, 0.02, 0.02, (0, FRONT_Y + 0.012, CAB_Z), plastic)
    hole = rounded_rect_prism("TubeHole", SCREEN_W + 0.01, SCREEN_H + 0.01, 0.1, SCREEN_R + 0.005, (SCREEN_X, FRONT_Y, CAB_Z))
    cut(front, hole)

    # Bezel step and chrome trim ring around the tube.
    bezel = rounded_rect_prism("Bezel", SCREEN_W + 0.06, SCREEN_H + 0.06, 0.012, SCREEN_R + 0.03, (SCREEN_X, FRONT_Y + 0.004, CAB_Z), plastic_grey)
    hole = rounded_rect_prism("BezelHole", SCREEN_W + 0.01, SCREEN_H + 0.01, 0.1, SCREEN_R + 0.005, (SCREEN_X, FRONT_Y, CAB_Z))
    cut(bezel, hole)
    trim = rounded_rect_prism("Trim", SCREEN_W + 0.022, SCREEN_H + 0.022, 0.006, SCREEN_R + 0.011, (SCREEN_X, FRONT_Y - 0.003, CAB_Z), chrome)
    hole = rounded_rect_prism("TrimHole", SCREEN_W + 0.01, SCREEN_H + 0.01, 0.1, SCREEN_R + 0.005, (SCREEN_X, FRONT_Y, CAB_Z))
    cut(trim, hole)

    # The tube: a flat rounded rectangle set back slightly, rendered as a holdout (transparent).
    screen = rounded_rect_prism("Screen", SCREEN_W + 0.012, SCREEN_H + 0.012, 0.004, SCREEN_R + 0.006, (SCREEN_X, FRONT_Y + 0.012, CAB_Z), tube)
    screen["pixel_tv_screen"] = True

    # Control panel.
    panel_top = CAB_Z + SCREEN_H / 2
    box("LabelPlate", (0.11, 0.004, 0.022), (PANEL_X, FRONT_Y - 0.002, panel_top), chrome)
    for i, dz in enumerate((0.07, 0.0)):
        z = panel_top - 0.06 - i * 0.085
        cylinder(f"KnobBase{i}", 0.032, 0.006, (PANEL_X, FRONT_Y - 0.003, z), plastic)
        k = cylinder(f"Knob{i}", 0.024, 0.028, (PANEL_X, FRONT_Y - 0.016, z), knob_mat)
        box(f"KnobMark{i}", (0.003, 0.002, 0.016), (PANEL_X, FRONT_Y - 0.031, z + 0.01), plastic)
    for i in range(6):
        x = PANEL_X - 0.035 + (i % 3) * 0.035
        z = CAB_Z - 0.04 - (i // 3) * 0.03
        box(f"Button{i}", (0.026, 0.01, 0.018), (x, FRONT_Y - 0.004, z), button_mat, bevel=0.002)
    for i in range(8):
        z = CAB_Z - 0.115 - i * 0.012
        box(f"Grille{i}", (0.10, 0.004, 0.004), (PANEL_X, FRONT_Y - 0.001, z), plastic_grey, bevel=0.0015)
    cylinder("LED", 0.004, 0.004, (PANEL_X - 0.045, FRONT_Y - 0.002, CAB_Z - CAB_H / 2 + 0.05), led, vertices=16)

    # Feet, sideboard and wall.
    for x in (-CAB_W / 2 + 0.07, CAB_W / 2 - 0.07):
        box("Foot", (0.08, 0.30, 0.08), (x, 0, 0.04), plastic, bevel=0.01)
    box("Sideboard", (3.4, 0.9, 0.6), (0, 0.05, -0.30), side_wood, bevel=0.01)
    box("Wall", (8, 0.05, 5), (0, 0.85, 1.2), wall_mat)

    # Lighting: warm key from the upper left, cool fill, a soft rim.
    def area(name, loc, rot, energy, color, size):
        bpy.ops.object.light_add(type="AREA", location=loc, rotation=rot)
        light = bpy.context.active_object
        light.name = name
        light.data.energy = energy
        light.data.color = color
        light.data.size = size
        return light

    area("Key", (-1.2, -1.6, 1.6), (math.radians(55), 0, math.radians(-35)), 260, (1.0, 0.86, 0.70), 1.2)
    area("Fill", (1.6, -1.4, 0.8), (math.radians(70), 0, math.radians(50)), 90, (0.75, 0.85, 1.0), 1.5)
    area("Top", (0, -0.2, 1.8), (0, 0, 0), 60, (1.0, 0.9, 0.8), 1.0)

    world = bpy.data.worlds.new("World")
    bpy.context.scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.02, 0.018, 0.016, 1)

    # Camera straight on, a little above the tube centre, framing the TV with room around it.
    bpy.ops.object.camera_add(location=(0.0, -2.05, CAB_Z + 0.06), rotation=(math.radians(88.3), 0, 0))
    cam = bpy.context.active_object
    cam.data.lens = 50
    cam.data.sensor_width = 36
    bpy.context.scene.camera = cam
    return screen, cam


def configure_render():
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = SAMPLES
    scene.cycles.use_denoising = True
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for backend in ("METAL", "OPTIX", "CUDA", "HIP"):
        try:
            prefs.compute_device_type = backend
            prefs.get_devices()
            if any(d.type == backend for d in prefs.devices):
                for d in prefs.devices:
                    d.use = True
                scene.cycles.device = "GPU"
                break
        except TypeError:
            continue
    scene.render.resolution_x = W
    scene.render.resolution_y = H
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True   # wall covers everything, so only the holdout tube is transparent
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.compression = 90
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"


def screen_rect(screen, cam):
    """Pixel rect (top-left origin) covering the tube's front face as seen by the camera."""
    scene = bpy.context.scene
    deps = bpy.context.evaluated_depsgraph_get()
    mesh = screen.evaluated_get(deps).data
    front_y = min((screen.matrix_world @ v.co).y for v in mesh.vertices)
    pts = []
    for v in mesh.vertices:
        world = screen.matrix_world @ v.co
        if abs(world.y - front_y) < 1e-4:
            p = world_to_camera_view(scene, cam, world)
            pts.append((p.x * W, (1 - p.y) * H))
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    x0, y0, x1, y1 = math.floor(min(xs)), math.floor(min(ys)), math.ceil(max(xs)), math.ceil(max(ys))
    px_per_m = (x1 - x0) / (SCREEN_W + 0.012)
    return dict(x=x0, y=y0, width=x1 - x0, height=y1 - y0), round((SCREEN_R + 0.006) * px_per_m)


def main():
    reset()
    screen, cam = build()
    configure_render()
    rect, radius = screen_rect(screen, cam)
    if BLEND:
        bpy.ops.wm.save_as_mainfile(filepath=BLEND)
    bpy.context.scene.render.filepath = OUT + ".png"
    bpy.ops.render.render(write_still=True)
    with open(OUT + ".json", "w") as f:
        json.dump({
            "name": "80s TV (Blender render)",
            "screen": rect,
            "screenCornerRadius": radius,
            "pictureLayer": "behindImage",
        }, f, indent=2, sort_keys=True)
        f.write("\n")
    print("PIXEL_TV_SCREEN", json.dumps(rect), "radius", radius)


main()
