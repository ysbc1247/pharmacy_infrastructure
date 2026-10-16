#!/usr/bin/env python3
"""Protocol 1: one heavy workload per user/host, bounded owned child lifetime.

Mirrored byte-for-byte in the four PharmNote repositories. Never unlink the lock
file: its inode is the shared coordination point, including after cancellation.
"""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import resource
import signal
import subprocess
import sys
import tempfile
import time
import uuid


def state_root():
    return Path.home() / "Library/Caches/PharmNote/workloads"


def private_directory(path):
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    if path.is_symlink() or path.stat().st_uid != os.getuid():
        raise RuntimeError("Workload state must be owned by the current user")
    path.chmod(0o700)


def write_json(path, value):
    fd, temp = tempfile.mkstemp(prefix=".receipt-", dir=path.parent)
    try:
        with os.fdopen(fd, "w") as stream:
            json.dump(value, stream, indent=2)
            stream.write("\n")
        os.replace(temp, path)
    finally:
        if os.path.exists(temp):
            os.unlink(temp)


def acquire(path, wait_seconds, cancelled):
    fd = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    if os.fstat(fd).st_uid != os.getuid():
        os.close(fd)
        raise RuntimeError("Workload lock belongs to another user")
    start = time.monotonic()
    try:
        while True:
            if cancelled():
                raise InterruptedError("Cancelled while waiting for the heavy workload slot")
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return fd
            except BlockingIOError:
                if time.monotonic() - start >= wait_seconds:
                    raise TimeoutError("Heavy workload slot is busy; no workload was started")
                time.sleep(0.2)
    except BaseException:
        os.close(fd)
        raise


def signal_group(child, sig):
    try:
        os.killpg(child.pid, sig)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        # Darwin can return EPERM, rather than ESRCH, for a group that vanished
        # between reaping and signaling. Never swallow a real live-group denial.
        child.poll()
        table = subprocess.check_output(
            ["ps", "-axo", "pgid=,stat="], text=True)
        live = [row for row in table.splitlines()
                if len(row.split()) == 2 and row.split()[0] == str(child.pid)
                and not row.split()[1].startswith("Z")]
        if not live:
            return False
        raise


def stop_group(child, grace):
    # The child is a new session leader; this never targets unrelated processes.
    if not signal_group(child, signal.SIGTERM):
        child.poll()
        return
    deadline = time.monotonic() + grace
    while time.monotonic() < deadline:
        child.poll()
        if not signal_group(child, 0):
            return
        time.sleep(0.1)
    signal_group(child, signal.SIGKILL)
    child.wait()


def run(args):
    if os.environ.get("PHARMNOTE_WORKLOAD_ACTIVE"):
        raise RuntimeError("Nested workload wrappers are forbidden; wrap only the heavy leaf command")
    if not args.command:
        raise ValueError("A command after -- is required")
    state = args.state_dir.expanduser().absolute()
    private_directory(state)
    run_id = uuid.uuid4().hex
    receipt = state / (run_id + ".json")
    requested = time.monotonic()
    cancelled = [0]
    child = None
    lock_fd = None
    previous = {}
    for sig in (signal.SIGINT, signal.SIGTERM):
        previous[sig] = signal.signal(sig, lambda number, _frame: cancelled.__setitem__(0, number))
    record = {"schema": 1, "id": run_id, "label": args.label, "resource": args.resource,
              "owner_pid": os.getpid(), "cwd": str(Path.cwd()), "status": "waiting",
              "requested_at": time.time(), "command_sha256": hashlib.sha256(
                  json.dumps(args.command).encode()).hexdigest()}
    write_json(receipt, record)
    try:
        if args.stop_file and args.stop_file.exists():
            raise RuntimeError("Stop request already exists; use a fresh task-owned path")
        if args.resource == "heavy":
            lock_fd = acquire(state / "heavy.lock", args.wait_seconds, lambda: cancelled[0])
        if cancelled[0]:
            raise InterruptedError("Cancelled before starting the workload")
        env = dict(os.environ, PHARMNOTE_WORKLOAD_ACTIVE=run_id)
        started = time.monotonic()
        child = subprocess.Popen(args.command, env=env, start_new_session=True,
                                 pass_fds=() if lock_fd is None else (lock_fd,))
        record.update(status="running", child_pid=child.pid,
                      started_at=time.time(), queue_seconds=started-requested)
        write_json(receipt, record)
        print(f"Workload {args.label}: acquired {args.resource} slot; receipt {receipt}", file=sys.stderr)
        reason = None
        while child.poll() is None:
            if cancelled[0]:
                reason = "cancelled"
            elif args.stop_file and args.stop_file.exists():
                reason = "stop-requested"
            elif time.monotonic() - started >= args.timeout_seconds:
                reason = "timeout"
            if reason:
                break
            time.sleep(0.2)
        code = child.returncode
        # Also remove any owned background descendants after the leader exits.
        stop_group(child, args.grace_seconds)
        code = (128 + cancelled[0]) if cancelled[0] else (124 if reason else code)
        usage = resource.getrusage(resource.RUSAGE_CHILDREN)
        record.update(status=reason or ("passed" if code == 0 else "failed"),
                      exit_code=code, run_seconds=time.monotonic()-started,
                      child_cpu_seconds=usage.ru_utime+usage.ru_stime,
                      child_maxrss_bytes=usage.ru_maxrss if sys.platform == "darwin" else usage.ru_maxrss*1024)
        return code if code >= 0 else 128-code
    except BaseException as error:
        record.update(status="cancelled" if cancelled[0] else "not-started", error=type(error).__name__)
        raise
    finally:
        if child is not None:
            stop_group(child, args.grace_seconds)
        if lock_fd is not None:
            os.close(lock_fd)
        record["finished_at"] = time.time()
        write_json(receipt, record)
        for sig, handler in previous.items():
            signal.signal(sig, handler)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--state-dir", type=Path, default=state_root())
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("status")
    command = sub.add_parser("run")
    command.add_argument("--label", required=True)
    command.add_argument("--resource", choices=("heavy", "runtime"), default="heavy")
    command.add_argument("--wait-seconds", type=float, default=1200)
    command.add_argument("--timeout-seconds", type=float, default=3600)
    command.add_argument("--grace-seconds", type=float, default=90)
    command.add_argument("--stop-file", type=Path)
    command.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args(argv)
    if args.action == "status":
        state = args.state_dir.expanduser().absolute()
        private_directory(state)
        try:
            fd = acquire(state / "heavy.lock", 0, lambda: False)
        except TimeoutError:
            print(json.dumps({"heavy_slot": "busy"}))
        else:
            os.close(fd)
            print(json.dumps({"heavy_slot": "available"}))
        return 0
    if args.command[:1] == ["--"]:
        args.command = args.command[1:]
    if args.wait_seconds < 0 or args.timeout_seconds <= 0 or args.grace_seconds < 0:
        parser.error("Wait/grace must be nonnegative; timeout must be positive")
    if len(args.label) > 100 or any(c in args.label for c in "\r\n"):
        parser.error("Use a short non-secret label")
    return run(args)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, ValueError, TimeoutError, InterruptedError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(75)
