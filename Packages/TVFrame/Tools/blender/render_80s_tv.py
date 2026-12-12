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

# A late-70s/80s Yugoslav-style colour set, modelled on Matej's reference photo:
# 67 x 44 x 40 cm, walnut-vinyl wrap on top and sides, black plastic front, big tube on
# the left, and a narrow column on the right with push buttons above a speaker grille.
CAB_W, CAB_H, CAB_D = 0.67, 0.44, 0.40
CAB_Z = CAB_H / 2                             # cabinet centre height (sits on the sideboard)
FRONT_Y = -CAB_D / 2                          # camera looks along +Y at the front face
SCREEN_W, SCREEN_H = 0.432, 0.324             # 4:3 tube (about a 22" set)
SCREEN_R = 0.045                              # tube corner radius
SCREEN_X = -CAB_W / 2 + 0.035 + SCREEN_W / 2  # screen sits left
COLUMN_W = 0.13
PANEL_X = CAB_W / 2 - 0.03 - COLUMN_W / 2     # control column on the right
APERTURE_W, APERTURE_H = SCREEN_W + 0.012, SCREEN_H + 0.012   # visible opening of the mask
APERTURE_R = SCREEN_R + 0.006
APERTURE_Y = FRONT_Y + 0.010                  # front face of the mask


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
    mapping.inputs["Rotation"].default_value = (math.radians(45), 0, 0)  # grain runs left-right on top and sides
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
    wood = wood_material("Walnut vinyl", (0.30, 0.13, 0.05), (0.13, 0.05, 0.02))
    side_wood = wood_material("Sideboard", (0.16, 0.08, 0.04), (0.06, 0.03, 0.015), scale=3.0)
    plastic = material("Black plastic", (0.010, 0.010, 0.010), roughness=0.38)
    plastic_matte = material("Matte black plastic", (0.014, 0.014, 0.013), roughness=0.7)
    mesh_mat = material("Speaker cloth", (0.008, 0.008, 0.008), roughness=0.95)
    button_mat = material("Buttons", (0.03, 0.03, 0.03), roughness=0.3)
    window_mat = material("Channel window", (0.06, 0.02, 0.015), roughness=0.15)
    wall_mat = material("Wallpaper", (0.11, 0.085, 0.06), roughness=0.9)
    tube = holdout_material()

    # Wood-vinyl shell (top, sides, back), slightly shorter in depth than the front.
    shell = box("Shell", (CAB_W, CAB_D - 0.03, CAB_H), (0, 0.015, CAB_Z), wood, bevel=0.012)
    bpy.context.view_layer.objects.active = shell
    bpy.ops.object.modifier_apply(modifier="Bevel")

    # Black plastic front with rounded edges, covering the whole face.
    front = box("Front", (CAB_W + 0.004, 0.04, CAB_H + 0.004), (0, FRONT_Y + 0.02, CAB_Z), plastic, bevel=0.014)
    bpy.context.view_layer.objects.active = front
    bpy.ops.object.modifier_apply(modifier="Bevel")
    # Opening in the front for the moulded mask around the tube.
    hole = rounded_rect_prism("MaskHole", SCREEN_W + 0.04, SCREEN_H + 0.04, 0.2, SCREEN_R + 0.02, (SCREEN_X, FRONT_Y, CAB_Z))
    cut(front, hole)

    # Recessed matte mask between the front and the tube; its opening is what you see of the tube.
    rim = rounded_rect_prism("Mask", SCREEN_W + 0.05, SCREEN_H + 0.05, 0.03, SCREEN_R + 0.025, (SCREEN_X, FRONT_Y + 0.025, CAB_Z), plastic_matte)
    hole = rounded_rect_prism("MaskOpening", APERTURE_W, APERTURE_H, 0.2, APERTURE_R, (SCREEN_X, FRONT_Y, CAB_Z))
    cut(rim, hole)

    # The tube sits behind the mask and is a bit larger than the opening, rendered as a
    # holdout (transparent) so the picture shows through.
    screen = rounded_rect_prism("Screen", APERTURE_W + 0.02, APERTURE_H + 0.02, 0.004, APERTURE_R + 0.01, (SCREEN_X, FRONT_Y + 0.045, CAB_Z), tube)
    screen["pixel_tv_screen"] = True

    # Thin groove separating the screen section from the control column.
    groove_x = PANEL_X - COLUMN_W / 2 - 0.012
    box("Groove", (0.003, 0.004, CAB_H - 0.03), (groove_x, FRONT_Y - 0.0005, CAB_Z), mesh_mat)

    # Control box at the top of the column: a recess with a row of small push buttons
    # and a dark red channel window.
    top = CAB_Z + CAB_H / 2 - 0.06
    recess = box("ControlRecess", (COLUMN_W, 0.01, 0.06), (PANEL_X, FRONT_Y - 0.002, top), plastic_matte, bevel=0.004)
    for i in range(5):
        x = PANEL_X - 0.04 + i * 0.016
        box(f"Button{i}", (0.009, 0.012, 0.02), (x, FRONT_Y - 0.007, top + 0.005), button_mat, bevel=0.0015)
    box("ChannelWindow", (0.026, 0.004, 0.026), (PANEL_X + 0.047, FRONT_Y - 0.007, top + 0.002), window_mat, bevel=0.002)
    box("PowerSwitch", (0.018, 0.012, 0.03), (PANEL_X - 0.058, FRONT_Y - 0.007, top), button_mat, bevel=0.002)

    # Speaker grille filling the rest of the column, with the round speaker behind the cloth.
    grille_h = CAB_H - 0.06 - 0.075
    grille_z = CAB_Z - CAB_H / 2 + 0.03 + grille_h / 2
    box("Grille", (COLUMN_W, 0.008, grille_h), (PANEL_X, FRONT_Y - 0.001, grille_z), mesh_mat, bevel=0.003)
    for i in range(int(grille_h / 0.006)):
        z = grille_z - grille_h / 2 + 0.004 + i * 0.006
        box(f"GrilleLine{i}", (COLUMN_W - 0.008, 0.002, 0.0012), (PANEL_X, FRONT_Y - 0.0055, z), plastic_matte)
    cylinder("SpeakerRing", 0.045, 0.003, (PANEL_X, FRONT_Y - 0.0068, grille_z - grille_h / 2 + 0.065), plastic_matte)
    cylinder("SpeakerCone", 0.040, 0.0035, (PANEL_X, FRONT_Y - 0.0072, grille_z - grille_h / 2 + 0.065), mesh_mat)

    # Sideboard and wall.
    box("Sideboard", (3.4, 0.9, 0.6), (0, 0.05, -0.30), side_wood, bevel=0.01)
    box("Wall", (8, 0.05, 5), (0, 0.6, 1.2), wall_mat)

    # Lighting: warm key from the upper left, a weak cool fill, a soft top light.
    def area(name, loc, rot, energy, color, size):
        bpy.ops.object.light_add(type="AREA", location=loc, rotation=rot)
        light = bpy.context.active_object
        light.name = name
        light.data.energy = energy
        light.data.color = color
        light.data.size = size
        return light

    area("Key", (-1.2, -1.5, 1.4), (math.radians(55), 0, math.radians(-38)), 110, (1.0, 0.85, 0.68), 1.0)
    area("Fill", (1.5, -1.3, 0.7), (math.radians(72), 0, math.radians(50)), 25, (0.75, 0.85, 1.0), 1.5)
    area("Top", (0, -0.3, 1.5), (0, 0, 0), 30, (1.0, 0.9, 0.8), 0.8)

    world = bpy.data.worlds.new("World")
    bpy.context.scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.01, 0.009, 0.008, 1)

    # Camera straight on (so the tube projects to an axis-aligned rectangle), a little
    # above the tube centre, framing the TV with room around it.
    bpy.ops.object.camera_add(location=(0.0, FRONT_Y - 1.70, CAB_Z + 0.05), rotation=(math.radians(88.3), 0, 0))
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
    scene.view_settings.look = "AgX - Punchy"


def screen_rect(screen, cam):
    """Pixel rect (top-left origin) of the mask opening, which is the visible part of the tube."""
    scene = bpy.context.scene
    pts = []
    for dx in (-APERTURE_W / 2, APERTURE_W / 2):
        for dz in (-APERTURE_H / 2, APERTURE_H / 2):
            p = world_to_camera_view(scene, cam, Vector((SCREEN_X + dx, APERTURE_Y, CAB_Z + dz)))
            pts.append((p.x * W, (1 - p.y) * H))
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    x0, y0, x1, y1 = round(min(xs)), round(min(ys)), round(max(xs)), round(max(ys))
    px_per_m = (x1 - x0) / APERTURE_W
    return dict(x=x0, y=y0, width=x1 - x0, height=y1 - y0), round(APERTURE_R * px_per_m)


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
            "name": "Yugoslav 80s TV (Blender render)",
            "screen": rect,
            "screenCornerRadius": radius,
            "pictureLayer": "behindImage",
        }, f, indent=2, sort_keys=True)
        f.write("\n")
    print("PIXEL_TV_SCREEN", json.dumps(rect), "radius", radius)


main()
