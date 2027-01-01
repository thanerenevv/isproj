import json
import math
import os
import sys

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

S = bpy.context.scene
CAM = bpy.data.objects["Cam"]


def args():
    tail = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = os.path.abspath(tail[0]) if tail else os.path.join(os.path.dirname(bpy.data.filepath), "out")
    scale = float(tail[1]) if len(tail) > 1 else 1.0
    return out, scale


def use_gpu():
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for kind in ("METAL", "OPTIX", "CUDA", "HIP", "ONEAPI"):
        try:
            prefs.compute_device_type = kind
        except TypeError:
            continue
        prefs.get_devices()
        devices = [d for d in prefs.devices if d.type == kind]
        if devices:
            for d in devices:
                d.use = True
            S.cycles.device = "GPU"
            return kind
    S.cycles.device = "CPU"
    return "CPU"


def place(exploded):
    gap = 1.6 if exploded else 0.0
    z = 0.0
    bpy.data.objects["Hot"].location = (0, 0, z)
    z += 0.4 + 0.19 + gap
    bpy.data.objects["Peltier"].location = (0, 0, z)
    z += 0.19 + 0.3 + gap
    bpy.data.objects["Cold"].location = (0, 0, z)
    z += 0.3 + 2.5 + 0.75 + gap * 1.25
    bpy.data.objects["Fan"].location = (0, 0, z)


def aim(center, azimuth, elevation, distance, lens):
    az = math.radians(azimuth)
    el = math.radians(elevation)
    CAM.location = center + Vector((
        -distance * math.cos(el) * math.sin(az),
        -distance * math.cos(el) * math.cos(az),
        distance * math.sin(el),
    ))
    CAM.rotation_euler = (center - CAM.location).to_track_quat("-Z", "Y").to_euler()
    CAM.data.lens = lens
    CAM.data.shift_x = 0
    CAM.data.shift_y = 0


def bounds():
    graph = bpy.context.evaluated_depsgraph_get()
    xs, ys = [], []
    for ob in S.objects:
        if ob.type not in ("MESH", "CURVE") or ob.hide_render or ob.name.endswith("Glow"):
            continue
        ev = ob.evaluated_get(graph)
        mesh = ev.to_mesh()
        for v in mesh.vertices:
            p = world_to_camera_view(S, CAM, ev.matrix_world @ v.co)
            xs.append(p.x)
            ys.append(p.y)
        ev.to_mesh_clear()
    return min(xs), max(xs), min(ys), max(ys)


def fit(width, height, fill):
    S.render.resolution_x = width
    S.render.resolution_y = height
    big = max(width, height)
    for _ in range(6):
        x0, x1, y0, y1 = bounds()
        CAM.data.lens *= min(fill / (x1 - x0), fill / (y1 - y0))
        x0, x1, y0, y1 = bounds()
        CAM.data.shift_x += ((x0 + x1) / 2 - 0.5) * width / big
        CAM.data.shift_y += ((y0 + y1) / 2 - 0.5) * height / big


def state(name, cold_glow):
    cold = bpy.data.materials["GlowCold"].node_tree.nodes["Principled BSDF"]
    warm = bpy.data.materials["GlowWarm"].node_tree.nodes["Principled BSDF"]
    cold.inputs["Emission Strength"].default_value = cold_glow if name == "cold" else 0.0
    warm.inputs["Emission Strength"].default_value = 40.0 if name == "dry" else 0.0
    spin = name in ("spin", "cold", "dry")
    driver = bpy.data.objects["FanRotor"].animation_data.drivers[0].driver
    driver.expression = "frame * 1.45" if spin else "frame * 0.0"
    rim = bpy.data.objects["Rim"].data
    rim.energy = 20000 if name == "cold" else 14000
    rim.color = (0.55, 0.8, 1.0) if name == "cold" else (0.75, 0.86, 1.0)
    S.frame_set(5)


def anchor(name, local):
    ob = bpy.data.objects[name]
    p = world_to_camera_view(S, CAM, ob.matrix_world @ Vector(local))
    return [round(p.x, 4), round(1 - p.y, 4)]


def render(path, file_format, color_mode="RGB", quality=90):
    S.render.image_settings.file_format = file_format
    S.render.image_settings.color_mode = color_mode
    if file_format == "JPEG":
        S.render.image_settings.quality = quality
    S.render.filepath = path
    bpy.ops.render.render(write_still=True)


def save_as(path, file_format, color_mode):
    S.render.image_settings.file_format = file_format
    S.render.image_settings.color_mode = color_mode
    bpy.data.images["Render Result"].save_render(path, scene=S)


def main():
    out, scale = args()
    os.makedirs(out, exist_ok=True)
    device = use_gpu()

    place(True)
    aim(Vector((0, 0, 3.6)), 36, 24, 92, 160)
    fit(500, 700, 0.86)
    S.render.resolution_x = 900
    S.render.resolution_y = 1260
    S.cycles.samples = max(int(128 * scale), 4)
    anchors = {
        "fan": anchor("Fan", (-3.0, 1.5, 0.0)),
        "peltier": anchor("Peltier", (-2.0, 1.0, 0.19)),
    }
    for name in ("off", "spin", "cold", "dry"):
        state(name, 7.0)
        render(os.path.join(out, "unit-%s.jpg" % name), "JPEG")

    place(False)
    aim(Vector((0, 0, 1.05)), 36, 30, 92, 200)
    fit(1024, 1024, 0.74)
    S.cycles.samples = max(int(192 * scale), 4)
    state("cold", 9.0)
    bpy.data.objects["FanRotor"].animation_data.drivers[0].driver.expression = "frame * 0.0"
    S.frame_set(5)
    render(os.path.join(out, "AppIcon.png"), "PNG")
    save_as(os.path.join(out, "AppIconTinted.png"), "PNG", "BW")
    S.render.resolution_x = 512
    S.render.resolution_y = 512
    render(os.path.join(out, "unit-icon.png"), "PNG")

    with open(os.path.join(out, "anchors.json"), "w") as f:
        json.dump(anchors, f, indent=2)
    print("rendered on %s into %s" % (device, out))
    print("anchors %s" % json.dumps(anchors))


main()
