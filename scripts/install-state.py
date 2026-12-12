"""Exclusive macOS bundle moves and identity-checked installer rollback."""
import ctypes
import os
import plistlib
import stat
import subprocess
import sys
from pathlib import Path

RENAME_EXCL = 0x00000004  # Darwin renamex_np exclusive destination flag.


def identity(path):
    info = path.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.geteuid():
        raise ValueError(f"Not an owned bundle directory: {path}")
    return f"{info.st_dev}:{info.st_ino}"


def checked_identity(path, check):
    expected = identity(path)
    check(path)
    if identity(path) != expected:
        raise ValueError(f"Bundle changed during validation: {path}")
    return expected


def bundle_identity(path, verify_signature=False):
    def check(bundle):
        with (bundle / "Contents" / "Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        if not isinstance(info, dict) or info.get("CFBundleIdentifier") != "com.steven.DesktopZones":
            raise ValueError(f"Refusing a different application: {bundle}")
        if verify_signature:
            subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(bundle)],
                           check=True, stdout=sys.stderr)
    return checked_identity(path, check)


def present(path):
    try:
        path.lstat()
        return True
    except FileNotFoundError:
        return False


def exclusive_rename(source, target):
    libc = ctypes.CDLL(None, use_errno=True)
    rename = libc.renamex_np
    rename.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
    rename.restype = ctypes.c_int
    if rename(os.fsencode(source), os.fsencode(target), RENAME_EXCL) != 0:
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code), str(source), str(target))


def move_owned(source, target, expected, rename=exclusive_rename):
    if not expected or identity(source) != expected or present(target):
        raise ValueError("Bundle source changed or destination is occupied")
    rename(source, target)
    if present(source) or identity(target) != expected:
        raise ValueError("Bundle move could not be verified")


def rollback(installed, staged, staged_id, backup, previous_id, rename=exclusive_rename):
    # First prove the old bundle is available, before moving the failed new one.
    if previous_id:
        if backup is None or not present(backup):
            if present(installed) and identity(installed) == previous_id:
                return
            raise ValueError("Previous bundle unavailable; preserve existing paths")
        if identity(backup) != previous_id:
            raise ValueError("Previous bundle changed; preserve existing paths")
    if present(installed):
        if not staged_id or identity(installed) != staged_id:
            raise ValueError("Install destination changed; refusing rollback")
        move_owned(installed, staged, staged_id, rename)
    if previous_id:
        move_owned(backup, installed, previous_id, rename)
    elif present(installed):
        raise ValueError("Expected the original install path to be absent")


def main(argv):
    action = argv[0]
    if action == "identity":
        print(identity(Path(argv[1])))
    elif action == "bundle-identity":
        print(bundle_identity(Path(argv[1]), verify_signature=len(argv) == 3 and argv[2] == "signed"))
    elif action == "move":
        move_owned(Path(argv[1]), Path(argv[2]), argv[3])
    elif action == "rollback":
        rollback(Path(argv[1]), Path(argv[2]), argv[3],
                 Path(argv[4]) if argv[4] else None, argv[5])
    else:
        raise ValueError("Unknown installer state action")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (OSError, ValueError, AttributeError, plistlib.InvalidFileException, subprocess.CalledProcessError) as error:
        sys.exit(f"Installer state check refused: {error}")
