# Registers the official MPFB source as a local Blender extension inside bpy (headless).
# Created By Shane BlackbuRn
import os, sys, importlib
R = "/tmp/claude-0/s/683851239547/scratchpad/blender/mpfb_home"
os.environ.setdefault("BLENDER_USER_RESOURCES", R)
import bpy, addon_utils

def boot():
    if not any(m.endswith("mpfb") for m in sys.modules if m.startswith("bl_ext")):
        addon_utils.enable("bl_ext.user_default.mpfb", default_set=True, handle_error=lambda e: (_ for _ in ()).throw(e))
    return {k.rsplit(".", 1)[-1]: v for k, v in sys.modules.items() if k.startswith("bl_ext.user_default.mpfb.services.")}

def svc(name, attr):
    for k, m in sys.modules.items():
        if k.endswith("mpfb.services." + name) or k.endswith("mpfb.entities." + name):
            return getattr(m, attr)
    return getattr(importlib.import_module("bl_ext.user_default.mpfb." + name), attr)
