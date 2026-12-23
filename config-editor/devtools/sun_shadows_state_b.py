"""Temporary Sun Shadows test, state B: Sun Shadows off with coverage and resolution still high.

Config Editor never writes this combination (turning Sun Shadows off also lowers Coverage
and Resolution), so this script sets it for one test launch and then puts the file back.

    python devtools\\sun_shadows_state_b.py status    what the file holds now (reads only)
    python devtools\\sun_shadows_state_b.py apply     back up, then change the one key
    python devtools\\sun_shadows_state_b.py restore   put the backed-up file back exactly

Rules it enforces:
- Apex and Config Editor must be closed for apply and restore.
- apply only runs from state A (csm_enabled 1, csm_coverage 2, csm_cascade_res 1024), so
  B differs from A in exactly one key. It changes csm_enabled "1" to "0" and nothing else,
  byte for byte, and refuses if a backup from an earlier run is still there.
- restore copies the backup back, checks it is identical, and only then deletes the backup.
  Before that it prints what Apex left in the file, which is part of the evidence.

--file PATH points it at another videoconfig.txt, for trying the script on a copy.
"""
import hashlib
import os
import re
import shutil
import subprocess
import sys

REAL_FILE = os.path.join(os.path.expanduser("~"), "Saved Games", "Respawn", "Apex", "local", "videoconfig.txt")
BACKUP_SUFFIX = ".sunshadows-test-backup"
STATE_A = {"csm_enabled": "1", "csm_coverage": "2", "csm_cascade_res": "1024"}
KEY_LINE = rb'("setting\.csm_enabled"\s+")(1)(")'


def values(data):
    found = {}
    for key in STATE_A:
        m = re.search(rb'"setting\.' + key.encode() + rb'"\s+"([^"]*)"', data)
        found[key] = m.group(1).decode() if m else None
    return found


def running(names):
    if os.name != "nt":
        return []
    try:
        out = subprocess.run(["tasklist", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout.lower()
    except Exception:
        return []
    return [n for n in names if f'"{n}"' in out]


def refuse_if_running():
    busy = running(["r5apex.exe", "r5apex_dx12.exe", "configeditor.exe"])
    if busy:
        sys.exit(f"Close these first: {', '.join(busy)}. Nothing was changed.")


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def status(path):
    data = open(path, "rb").read()
    print(f"File:   {path}")
    for key, value in values(data).items():
        print(f"  {key:<16} {value}")
    backup = path + BACKUP_SUFFIX
    print(f"Backup: {'present (restore not done yet)' if os.path.exists(backup) else 'none'}")
    now = values(data)
    if now == STATE_A:
        print("State:  A (on, high, 1024)")
    elif now == dict(STATE_A, csm_enabled="0"):
        print("State:  B (off, high, 1024)")
    elif now == {"csm_enabled": "0", "csm_coverage": "1", "csm_cascade_res": "128"}:
        print("State:  C (off the way Config Editor writes it)")
    else:
        print("State:  none of A, B or C")


def apply(path):
    refuse_if_running()
    backup = path + BACKUP_SUFFIX
    if os.path.exists(backup):
        sys.exit(f"A backup from an earlier run exists: {backup}\nRun restore first. Nothing was changed.")
    if not os.access(path, os.W_OK):
        sys.exit("videoconfig.txt is read-only (Lock Config File is on). Turn the lock off first. Nothing was changed.")
    data = open(path, "rb").read()
    now = values(data)
    if now != STATE_A:
        sys.exit("The file is not in state A, so B would differ in more than one key.\n"
                 f"  now:      {now}\n  expected: {STATE_A}\n"
                 "Set Sun Shadows On, Coverage High, Resolution High in Config Editor, Apply, then retry. Nothing was changed.")
    new, count = re.subn(KEY_LINE, rb"\g<1>0\g<3>", data)
    if count != 1:
        sys.exit(f"Expected exactly one csm_enabled line, found {count}. Nothing was changed.")
    shutil.copy2(path, backup)
    if sha(backup) != hashlib.sha256(data).hexdigest():
        os.remove(backup)
        sys.exit("The backup did not match the original. Nothing was changed.")
    with open(path, "wb") as f:
        f.write(new)
    changed = [(a, b) for a, b in zip(data.splitlines(), new.splitlines()) if a != b]
    print(f"Backed up to: {backup}")
    print("Changed exactly one line:")
    for before, after in changed:
        print(f"  before: {before.decode().strip()}")
        print(f"  after:  {after.decode().strip()}")
    print("Now launch Apex (not from Config Editor), take the screenshots, exit Apex, then run restore.")


def restore(path):
    refuse_if_running()
    backup = path + BACKUP_SUFFIX
    if not os.path.exists(backup):
        sys.exit(f"No backup at {backup}. Nothing to restore.")
    if os.path.exists(path):
        left = values(open(path, "rb").read())
        print("What the file held before restoring (Apex may have rewritten it on exit):")
        for key, value in left.items():
            print(f"  {key:<16} {value}")
    shutil.copy2(backup, path)
    if sha(path) != sha(backup):
        sys.exit(f"Restored file does not match the backup. The backup is kept at {backup}.")
    os.remove(backup)
    print(f"Restored {path} exactly as it was before apply. Backup removed.")


def main():
    args = sys.argv[1:]
    path = REAL_FILE
    if "--file" in args:
        i = args.index("--file")
        path = args[i + 1]
        del args[i:i + 2]
    if len(args) != 1 or args[0] not in ("status", "apply", "restore"):
        sys.exit(__doc__)
    if not os.path.exists(path):
        sys.exit(f"Not found: {path}")
    {"status": status, "apply": apply, "restore": restore}[args[0]](path)


if __name__ == "__main__":
    main()
