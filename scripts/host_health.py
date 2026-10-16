#!/usr/bin/env python3
"""Read-only macOS sampling; no commands, environment or credentials are recorded."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import time


def sample():
    vm = subprocess.check_output(["vm_stat"], text=True)
    page_size = int(re.search(r"page size of (\d+)", vm)[1])
    counters = {key: int(value) for key, value in re.findall(r"^([^:\n]+):\s+(\d+)\.", vm, re.M)}
    raw = subprocess.check_output(["ps", "-axo", "pid,ppid,%cpu,rss,comm"], text=True)
    processes = []
    for line in raw.splitlines()[1:]:
        fields = line.split(None, 4)
        if len(fields) == 5:
            processes.append({"pid": int(fields[0]), "parent": int(fields[1]), "cpu_percent": float(fields[2]),
                              "rss_bytes": int(fields[3])*1024, "name": Path(fields[4]).name})
    return {"time": time.time(), "page_size": page_size, "counters": counters,
            "swap": subprocess.check_output(["sysctl", "vm.swapusage"], text=True).strip(),
            "top_cpu": sorted(processes, key=lambda p: p["cpu_percent"], reverse=True)[:10]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seconds", type=int, default=20)
    args = parser.parse_args()
    if not 1 <= args.seconds <= 60:
        parser.error("Sample for 1-60 seconds")
    first = sample()
    time.sleep(args.seconds)
    last = sample()
    print(json.dumps({"samples": [first, last], "elapsed_seconds": last["time"]-first["time"],
                      "swap_in_bytes": (last["counters"]["Swapins"]-first["counters"]["Swapins"])*last["page_size"],
                      "swap_out_bytes": (last["counters"]["Swapouts"]-first["counters"]["Swapouts"])*last["page_size"]}, indent=2))


if __name__ == "__main__":
    main()
