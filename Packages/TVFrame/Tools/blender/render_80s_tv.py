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
SCREEN_R = 0.0195                             # tube corner radius (visible opening ~2.5 cm)
SCREEN_X = -CAB_W / 2 + 0.035 + SCREEN_W / 2  # screen sits left
COLUMN_W = 0.13
PANEL_X = CAB_W / 2 - 0.03 - COLUMN_W / 2     # control column on the right
APERTURE_W, APERTURE_H = SCREEN_W + 0.012, SCREEN_H + 0.012   # visible opening of the mask
APERTURE_R = SCREEN_R + 0.006
APERTURE_Y = FRONT_Y + 0.010                  # front face of the mask
LIP = 0.012                                   # wood edge visible around the black front
FACE_Y = FRONT_Y + 0.003                      # black front sits a few mm inside the wood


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


def perforated_material(name, pitch=0.0025):
    """Black plastic with a fine grid of round holes, like the speaker grille on the set."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.6
    coord = nt.nodes.new("ShaderNodeTexCoord")
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.feature = "F1"
    vor.inputs["Scale"].default_value = 1.0 / pitch
    vor.inputs["Randomness"].default_value = 0.0
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    ramp.color_ramp.elements[0].color = (0.0, 0.0, 0.0, 1)
    ramp.color_ramp.elements[1].position = 0.32
    ramp.color_ramp.elements[1].color = (0.009, 0.009, 0.009, 1)
    nt.links.new(coord.outputs["Object"], vor.inputs["Vector"])
    nt.links.new(vor.outputs["Distance"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.4
    nt.links.new(ramp.outputs["Color"], bump.inputs["Height"])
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
    wood = material("Walnut vinyl (flat)", (0.11, 0.04, 0.017), roughness=0.45)  # single colour, no grain
    desk_mat = material("Desk", (0.035, 0.035, 0.035), roughness=0.6)
    plastic = material("Black plastic", (0.0045, 0.0045, 0.0045), roughness=0.32)
    plastic_matte = material("Matte black plastic", (0.006, 0.006, 0.0055), roughness=0.6)
    mesh_mat = perforated_material("Speaker mesh")
    button_mat = material("Buttons", (0.02, 0.02, 0.02), roughness=0.3)
    window_mat = material("Channel window", (0.022, 0.008, 0.007), roughness=0.1)
    wall_mat = material("Wall", (0.035, 0.035, 0.035), roughness=0.9)
    tube = holdout_material()

    # Wood-vinyl shell wrapping top, sides and bottom. Its front is open: a cavity the
    # black front sits in, deep enough for the mask and the tube behind it, with a thin
    # wood lip left around the black front as on the reference set.
    shell = box("Shell", (CAB_W, CAB_D, CAB_H), (0, 0, CAB_Z), wood, bevel=0.012)
    bpy.context.view_layer.objects.active = shell
    bpy.ops.object.modifier_apply(modifier="Bevel")
    cavity = box("Cavity", (CAB_W - 2 * LIP, 0.24, CAB_H - 2 * LIP), (0, FRONT_Y, CAB_Z), wood)
    cut(shell, cavity)

    # Black plastic front with rounded edges, set a few mm back inside the wood lip.
    front = box("Front", (CAB_W - 2 * LIP, 0.04, CAB_H - 2 * LIP), (0, FACE_Y + 0.02, CAB_Z), plastic, bevel=0.008)
    bpy.context.view_layer.objects.active = front
    bpy.ops.object.modifier_apply(modifier="Bevel")
    # Opening in the front for the moulded mask around the tube.
    hole = rounded_rect_prism("MaskHole", SCREEN_W + 0.04, SCREEN_H + 0.04, 0.2, SCREEN_R + 0.02, (SCREEN_X, FRONT_Y, CAB_Z))
    cut(front, hole)

    # Recessed matte mask between the front and the tube; its opening is what you see of the tube.
    rim = rounded_rect_prism("Mask", SCREEN_W + 0.05, SCREEN_H + 0.05, 0.03, SCREEN_R + 0.025, (SCREEN_X, FRONT_Y + 0.025, CAB_Z), plastic_matte)
    hole = rounded_rect_prism("MaskOpening", APERTURE_W, APERTURE_H, 0.2, APERTURE_R, (SCREEN_X, FRONT_Y, CAB_Z))
    cut(rim, hole)

    # The tube is a holdout (transparent) so the picture shows through. It sits just
    # behind the mask's front face and is larger than the opening: set deeper, the walls
    # of the opening would hide its edges from the raised, off-centre camera and the
    # hole would come out smaller than the rect in the JSON.
    screen = rounded_rect_prism("Screen", APERTURE_W + 0.02, APERTURE_H + 0.02, 0.004, APERTURE_R + 0.01, (SCREEN_X, APERTURE_Y + 0.004, CAB_Z), tube)
    screen["pixel_tv_screen"] = True

    # Thin groove separating the screen section from the control column.
    groove_x = PANEL_X - COLUMN_W / 2 - 0.014
    cut(front, box("GrooveCut", (0.003, 0.006, CAB_H - 2 * LIP - 0.03), (groove_x, FACE_Y, CAB_Z), plastic))

    # Control box at the top of the column, recessed into the front: a slide switch on
    # the left, four small push buttons and a dark channel window on the right.
    ctrl_h = 0.062
    ctrl_z = CAB_Z + CAB_H / 2 - LIP - 0.028 - ctrl_h / 2
    cut(front, rounded_rect_prism("ControlCut", COLUMN_W, ctrl_h, 0.016, 0.004, (PANEL_X, FACE_Y, ctrl_z)))
    back_y = FACE_Y + 0.008
    box("ControlPlate", (COLUMN_W, 0.004, ctrl_h), (PANEL_X, back_y + 0.001, ctrl_z), plastic_matte)
    box("PowerSlot", (0.022, 0.004, 0.034), (PANEL_X - 0.044, back_y - 0.001, ctrl_z), mesh_mat, bevel=0.002)
    box("PowerSwitch", (0.010, 0.008, 0.016), (PANEL_X - 0.044, back_y - 0.003, ctrl_z + 0.006), button_mat, bevel=0.0015)
    for i in range(4):
        box(f"Button{i}", (0.008, 0.008, 0.012), (PANEL_X - 0.019 + i * 0.013, back_y - 0.003, ctrl_z + 0.004), button_mat, bevel=0.0015)
    box("ChannelWindow", (0.026, 0.004, 0.036), (PANEL_X + 0.044, back_y - 0.001, ctrl_z), window_mat, bevel=0.002)

    # Tall perforated speaker grille below it, recessed, with the round speaker showing
    # faintly through the mesh near the bottom.
    grille_top = ctrl_z - ctrl_h / 2 - 0.014
    grille_bottom = CAB_Z - CAB_H / 2 + LIP + 0.022
    grille_h = grille_top - grille_bottom
    grille_z = (grille_top + grille_bottom) / 2
    cut(front, rounded_rect_prism("GrilleCut", COLUMN_W, grille_h, 0.016, 0.004, (PANEL_X, FACE_Y, grille_z)))
    box("Grille", (COLUMN_W, 0.004, grille_h), (PANEL_X, back_y + 0.001, grille_z), mesh_mat)
    speaker_z = grille_bottom + 0.062
    cylinder("SpeakerRing", 0.047, 0.003, (PANEL_X, back_y - 0.0005, speaker_z), mesh_mat, vertices=96)
    cylinder("SpeakerCone", 0.043, 0.003, (PANEL_X, back_y - 0.0003, speaker_z), mesh_mat, vertices=96)

    # Smooth only across gentle angles, so bevels stay round while the flat faces left
    # by the boolean cuts and the cylinder caps keep crisp normals.
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH":
            obj.select_set(True)
            bpy.context.view_layer.objects.active = obj
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(35))
    bpy.ops.object.select_all(action="DESELECT")

    # Sideboard and wall.
    box("Desk", (6, 2.0, 0.6), (0, -0.3, -0.30), desk_mat)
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

    # Dim room: one soft spot above and in front of the TV makes a pool of light on the
    # desk and wall that falls off to near black toward the edges of the frame, plus a
    # very weak fill so the black front still shows its shape.
    bpy.ops.object.light_add(type="SPOT", location=(0, -1.1, 1.5))
    spot = bpy.context.active_object
    spot.name = "Pool"
    spot.data.energy = 120
    spot.data.color = (1.0, 0.92, 0.82)
    spot.data.spot_size = math.radians(70)
    spot.data.spot_blend = 1.0
    spot.data.shadow_soft_size = 0.4
    direction = Vector((0, 0.1, CAB_Z)) - spot.location
    spot.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    area("Fill", (1.2, -1.5, 0.6), (math.radians(75), 0, math.radians(40)), 6, (0.8, 0.85, 1.0), 1.5)

    world = bpy.data.worlds.new("World")
    bpy.context.scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.0, 0.0, 0.0, 1)

    # Camera exactly level and square to the front, so the tube projects to an
    # axis-aligned rectangle. It sits a little above the cabinet so a sliver of the wood
    # top shows, and a vertical lens shift (not a tilt) frames the TV.
    cam_dist, cam_z, aim_z = 1.70, CAB_H + 0.08, CAB_Z + 0.03
    bpy.ops.object.camera_add(location=(0.0, FRONT_Y - cam_dist, cam_z), rotation=(math.radians(90), 0, 0))
    cam = bpy.context.active_object
    cam.data.lens = 50
    cam.data.sensor_width = 36
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.shift_y = (aim_z - cam_z) / (cam_dist * cam.data.sensor_width / cam.data.lens)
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
