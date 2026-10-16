#!/usr/bin/env python3
"""Reuse only explicit local validation with identical files, command and environment.

CI always executes. Receipts contain hashes, never command arguments or environment
values. Runtime, device, external-source and release evidence cannot use this cache.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import host_workload


def fingerprint(command):
    root = Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip())
    paths = subprocess.check_output(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=root).split(b"\0")
    digest = hashlib.sha256()
    for raw in sorted(set(paths)-{b""}):
        path = root / os.fsdecode(raw)
        # Keep all tracked instructions and docs: conservative invalidation avoids
        # hiding a changed gate. Ignored dependencies require the explicit digest below.
        digest.update(raw + b"\0")
        if path.is_symlink():
            digest.update(b"link:" + os.fsencode(os.readlink(path)))
        elif path.is_file():
            digest.update(str(path.stat().st_mode).encode())
            with path.open("rb") as source:
                for block in iter(lambda: source.read(1024*1024), b""):
                    digest.update(block)
        elif path.exists():
            raise RuntimeError("Submodules and special files require fresh validation")
        else:
            digest.update(b"deleted")
    digest.update(json.dumps(command).encode())
    digest.update(json.dumps(sorted(os.environ.items())).encode())
    return root, digest.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--label", required=True)
    parser.add_argument("--reuse", action="store_true")
    parser.add_argument("--environment-digest", required=True,
                        help="Digest of toolchain/dependency/runtime inputs outside Git")
    parser.add_argument("--max-age-seconds", type=int, default=1800)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.command[:1] == ["--"]:
        args.command = args.command[1:]
    if not args.command or args.max_age_seconds <= 0:
        parser.error("Supply a command and positive receipt lifetime")
    if len(args.environment_digest) != 64 or any(c not in "0123456789abcdef" for c in args.environment_digest):
        parser.error("Environment digest must be SHA-256, not a label or credential")
    root, key = fingerprint(args.command)
    key = hashlib.sha256((str(root)+key+args.environment_digest).encode()).hexdigest()
    directory = host_workload.state_root().parent / "validation"
    host_workload.private_directory(directory)
    receipt = directory / (key + ".json")
    now = time.time()
    if args.reuse and not os.environ.get("CI") and receipt.is_file():
        saved = json.loads(receipt.read_text())
        if saved.get("exit_code") == 0 and 0 <= now-saved["finished_at"] <= args.max_age_seconds:
            print(f"Reused local validation receipt: {receipt}")
            return 0
    # Never reuse an old success after a failed or interrupted revalidation.
    receipt.unlink(missing_ok=True)
    code = host_workload.main(["run", "--label", args.label, "--", *args.command])
    _, after = fingerprint(args.command)
    after = hashlib.sha256((str(root)+after+args.environment_digest).encode()).hexdigest()
    if code == 0 and after == key:
        host_workload.write_json(receipt, {"schema": 1, "fingerprint": key, "exit_code": 0,
                                         "finished_at": time.time(), "duration_seconds": time.time()-now})
    return code


if __name__ == "__main__":
    sys.exit(main())
