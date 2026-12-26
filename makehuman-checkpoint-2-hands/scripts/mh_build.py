# Builds one realistic MakeHuman (MPFB, CC0 assets) office worker, headless.
# Created By Shane BlackbuRn
import sys, json, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mpfb_boot, bpy
mpfb_boot.boot()
HS = mpfb_boot.svc("humanservice", "HumanService")
AS = mpfb_boot.svc("assetservice", "AssetService")
TS = mpfb_boot.svc("targetservice", "TargetService")
HOP = mpfb_boot.svc("objectproperties", "HumanObjectProperties")

SPEC = {
    "name": "office_worker_m1",
    "macro": {"gender": 1.0, "age": 0.62, "muscle": 0.55, "weight": 0.58, "height": 0.55,
              "proportions": 0.6, "african": 0.15, "asian": 0.10, "caucasian": 0.75},
    "skin": "middleage_caucasian_male.mhmat",
    "rig": "default",
    "assets": [
        ("eyes", "high-poly.mhclo", "Eyes"),
        ("eyebrows", "eyebrow001.mhclo", "Eyebrows"),
        ("eyelashes", "eyelashes01.mhclo", "Eyelashes"),
        ("teeth", "teeth_base.mhclo", "Teeth"),
        ("tongue", "tongue01.mhclo", "Tongue"),
        ("hair", "short02.mhclo", "Hair"),
        ("clothes", "male_casualsuit03.mhclo", "Clothes"),
        ("clothes", "shoes01.mhclo", "Clothes"),
    ],
}

def build(spec=SPEC):
    for o in list(bpy.data.objects): bpy.data.objects.remove(o, do_unlink=True)
    bm = HS.create_human()
    for k, v in spec["macro"].items():
        HOP.set_value(k, v, entity_reference=bm)
    TS.reapply_macro_details(bm)
    # Optional body-detail targets (MPFB data/targets/<group>/<name>.target.gz) applied before the rig
    # and clothes are fitted, so both follow the refined shape. (D-B4 hand refinement.)
    tdir = os.path.join(os.path.dirname(TS.__module__ and sys.modules[TS.__module__].__file__), "..", "data", "targets")
    for name, w in spec.get("targets", {}).items():
        TS.load_target(bm, os.path.normpath(os.path.join(tdir, name + ".target.gz")), weight=w)
    HS.set_character_skin(AS.find_asset_absolute_path(spec["skin"], asset_subdir="skins"), bm, skin_type="MAKESKIN")
    rig = HS.add_builtin_rig(bm, spec["rig"])
    used = []
    for sub, f, t in spec["assets"]:
        p = AS.find_asset_absolute_path(f, asset_subdir=sub)
        if p is None: raise RuntimeError("missing asset " + f)
        HS.add_mhclo_asset(p, bm, asset_type=t, material_type="MAKESKIN")
        used.append(os.path.relpath(p, os.path.dirname(os.path.dirname(os.path.dirname(p)))))
    return rig, bm, used

if __name__ == "__main__":
    rig, bm, used = build()
    print("BONES", len(rig.data.bones), [b.name for b in rig.data.bones][:200])
    print("OBJECTS", [(o.name, o.type, len(o.data.vertices) if o.type == "MESH" else 0) for o in bpy.data.objects])
    print("DIMS", tuple(round(x, 3) for x in bm.dimensions))
    print("USED", used)
    bpy.ops.wm.save_as_mainfile(filepath="/tmp/claude-0/s/683851239547/scratchpad/blender/mh_test.blend")
