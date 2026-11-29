import bpy, sys, math
from mathutils import Vector

out = sys.argv[sys.argv.index("--") + 1]
scene = bpy.context.scene

meshes = [o for o in scene.objects if o.type == 'MESH']
mn = Vector((1e9, 1e9, 1e9)); mx = Vector((-1e9, -1e9, -1e9))
for o in meshes:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        mn = Vector(map(min, mn, w)); mx = Vector(map(max, mx, w))
print("BOUNDS", tuple(round(v, 1) for v in mn), tuple(round(v, 1) for v in mx))

cam_data = bpy.data.cameras.new("TopCam")
cam_data.type = 'ORTHO'
cam_data.ortho_scale = max(mx.x - mn.x, mx.y - mn.y)
cam = bpy.data.objects.new("TopCam", cam_data)
scene.collection.objects.link(cam)
cam.location = ((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mx.z + 100)
cam.rotation_euler = (0, 0, 0)
scene.camera = cam

scene.render.engine = 'BLENDER_WORKBENCH'
scene.display.shading.light = 'FLAT'
scene.display.shading.color_type = 'TEXTURE'
scene.render.resolution_x = 1344
scene.render.resolution_y = int(1344 * (mx.y - mn.y) / (mx.x - mn.x))
scene.render.filepath = out
bpy.ops.render.render(write_still=True)

# height pass: color by Z
scene.display.shading.color_type = 'SINGLE'
scene.display.shading.light = 'MATCAP'
scene.render.filepath = out.replace(".png", "_shaded.png")
bpy.ops.render.render(write_still=True)
