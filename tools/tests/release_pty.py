#!/usr/bin/python3 -I
# Drives tools/release/rbsb-release on a real pseudo-terminal, as Shano will use it: the
# passphrase is typed at prompts, must not be echoed, must be asked twice at keygen (a mismatch is
# refused, nothing written), and signing needs "yes" typed at the terminal.
#   release_pty.py TOOL WORKDIR TEST_PASSPHRASE RELEASE_DIR
# TEST passphrases only. Exit 0 when every check passes. Created By Shane BlackbuRn
import os
import pty
import select
import shutil
import subprocess
import sys
import time

TOOL, WORK, PW, REL = sys.argv[1:5]


def session(args, answers, timeout=60):
    """Runs the tool on a new terminal; answers each expected prompt in turn. Returns (code, text)."""
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp("python3", ["python3", "-I", TOOL] + args)
    out = b""
    pending = list(answers)
    deadline = time.time() + timeout
    status = None
    while time.time() < deadline:
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                chunk = b""
            if not chunk:
                break
            out += chunk
            while pending and pending[0][0].lower().encode() in out.split(b"\x00")[-1].lower():
                prompt, reply = pending[0][0], pending[0][1]
                if len(pending[0]) > 2:
                    pending[0][2]()  # something done while the prompt waits (e.g. edit a file)
                pending.pop(0)
                out += b"\x00"  # marks the point already answered
                os.write(fd, reply.encode() + b"\n")
        done, st = os.waitpid(pid, os.WNOHANG)
        if done:
            status = st
            try:
                while True:
                    r, _, _ = select.select([fd], [], [], 0.2)
                    if not r:
                        break
                    chunk = os.read(fd, 4096)
                    if not chunk:
                        break
                    out += chunk
            except OSError:
                pass
            break
    if status is None:
        os.kill(pid, 9)
        _, status = os.waitpid(pid, 0)
    os.close(fd)
    return os.waitstatus_to_exitcode(status), out.replace(b"\x00", b"").decode("utf-8", "replace")


failures = []


def expect(label, cond, text=""):
    print("    %s %s" % ("ok  " if cond else "FAIL", label))
    if not cond:
        failures.append(label)
        if text:
            print("      output was:\n" + "\n".join("      | " + l for l in text.splitlines()))


os.makedirs(WORK, exist_ok=True)
k1 = os.path.join(WORK, "key-mismatch")
code, text = session(["keygen", k1], [("passphrase", PW), ("again", PW + "x")])
expect("a mismatched second passphrase is refused", code == 1 and "match" in text.lower(), text)
expect("and nothing is written", not os.path.exists(k1))

klong = os.path.join(WORK, "key-long")
code, text = session(["keygen", klong], [("passphrase", "p" * 513), ("again", "p" * 513)])
expect("on a terminal, a 513-byte passphrase is refused with the limit named, nothing written",
       code == 1 and "512" in text and not os.path.exists(klong), text)

k2 = os.path.join(WORK, "key")
code, text = session(["keygen", k2], [("passphrase", PW), ("again", PW)])
expect("keygen on a terminal succeeds", code == 0 and os.path.isfile(os.path.join(k2, "release-key.enc.pem")), text)
expect("the typed passphrase is not echoed", PW not in text, text)

kid = subprocess.run(["python3", "-I", TOOL, "key-id", os.path.join(k2, "release-key.pub.pem")],
                     capture_output=True, text=True).stdout.strip()
rel = os.path.join(WORK, "rel")
shutil.copytree(REL, rel)
deb = [n for n in os.listdir(rel) if n.endswith(".deb")][0]
manifest = os.path.join(rel, deb + ".manifest.json")
for n in os.listdir(rel):
    if n.endswith(".sig"):
        os.remove(os.path.join(rel, n))
# Rewrite the description for this key (only key_id changes; it stays canonical).
raw = open(manifest).read()
import json  # noqa: E402
m = json.loads(raw)
m["key_id"] = kid
open(manifest, "w").write(json.dumps(m, sort_keys=True, separators=(",", ":")))
args = ["sign", manifest, "--key", os.path.join(k2, "release-key.enc.pem"), "--trust", os.path.join(k2, "trust.json")]

code, text = session(args, [("yes", "no")])
expect("answering anything but 'yes' signs nothing", code == 1 and not os.path.exists(manifest + ".sig"), text)
code, text = session(args, [("yes", "yes"), ("passphrase", PW)])
expect("typing 'yes' then the passphrase signs", code == 0 and os.path.getsize(manifest + ".sig") == 384, text)
expect("the passphrase is not echoed while signing", PW not in text, text)
expect("the confirmation shows the version and the package's SHA-256", m["version"] in text and m["deb"]["sha256"] in text, text)
# A description changed while the "yes" prompt waits: refused, nothing written.
os.remove(manifest + ".sig")


def tamper():
    edited = dict(m, notes="Changed while the confirmation was waiting.")
    with open(manifest, "w") as f:
        f.write(json.dumps(edited, sort_keys=True, separators=(",", ":")))


code, text = session(args, [("yes", "yes", tamper), ("passphrase", PW)])
expect("a description changed during confirmation is refused, and no signature is written",
       code == 1 and "changed" in text.lower() and not os.path.exists(manifest + ".sig"), text)
sys.exit(1 if failures else 0)
