# Joint-alignment re-check with the D-B4 hand settings. Created By Shane BlackbuRn
import sys, os, runpy; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mpfb_boot; mpfb_boot.boot()
import mh_build
sys.argv = [sys.argv[0], "--", "x", "after", "--norender"]
import importlib.util
spec = importlib.util.spec_from_file_location("mhh", os.path.join(os.path.dirname(os.path.abspath(__file__)), "mh_hands.py"))
t = None
src = open(spec.origin).read(); i = src.index("VARIANTS = {"); j = src.index("V = VARIANTS[VAR]")
ns = {"__name__": "x"}; exec(src[i:j], ns)
mh_build.SPEC["targets"] = ns["VARIANTS"]["after"]["targets"]
runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)), "mh_joint.py"), run_name="__main__")
