import bpy
from collections import Counter
print("SCENES", [s.name for s in bpy.data.scenes])
for c in bpy.data.collections: print("COLL", c.name, len(c.objects))
objs=bpy.data.objects
print("NOBJ", len(objs))
types=Counter(o.type for o in objs); print("TYPES", types)
for o in sorted(objs, key=lambda o:-(len(o.data.vertices) if o.type=='MESH' else 0))[:40]:
    dims=tuple(round(x,1) for x in o.dimensions)
    mods=[m.type for m in getattr(o,'modifiers',[])]
    nv=len(o.data.vertices) if o.type=='MESH' else 0
    print("OBJ", o.name, o.type, "verts",nv, "dims",dims, "loc",tuple(round(x,1) for x in o.location), "mods",mods, "parent", o.parent.name if o.parent else None, "colls",[c.name for c in o.users_collection])
print("SUFFIXES", Counter(o.name.split('-')[-1] for o in objs if '-' in o.name))
print("MATS", [m.name for m in bpy.data.materials])
