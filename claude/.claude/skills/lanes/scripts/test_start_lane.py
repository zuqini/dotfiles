#!/usr/bin/env python3
"""Launch outcomes for start-lane.sh against a stub claude, under /bin/bash (3.2 on macOS). Run: python3 -I test_start_lane.py"""
import os
import shutil
import subprocess
import sys
import tempfile

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "start-lane.sh")
BASH = "/bin/bash" if os.path.exists("/bin/bash") else shutil.which("bash")

# Each --bg takes the next step of the plan: start, settle (ends with no transcript), hang, late (hangs, then starts
# once the next lane is launched), or garbled (prints no id). Ids are a1, a2, ... in launch order.
CLAUDE = r'''
import json, os, re, sys

root = os.environ["CLAUDE_CONFIG_DIR"]
args = sys.argv[1:]


def start(lane):
    job = json.load(open(os.path.join(root, "jobs", lane, "state.json")))
    project = os.path.join(root, "projects", re.sub(r"[^A-Za-z0-9]", "-", job["cwd"]))
    os.makedirs(project, exist_ok=True)
    open(os.path.join(project, job["sessionId"] + ".jsonl"), "w").close()


if args[0] == "agents":
    print("[]")
elif args[0] == "--version":
    print("2.1.318 (Claude Code)")
elif args[0] == "--bg":
    plan = open(os.path.join(root, "plan")).read().split()
    launched = os.path.join(root, "launched")
    earlier = open(launched).read().split() if os.path.exists(launched) else []
    step, lane = plan[len(earlier)], "a%d" % (len(earlier) + 1)
    for i, other in enumerate(earlier):
        if plan[i] == "late":
            start(other)
    os.makedirs(os.path.join(root, "jobs", lane))
    with open(os.path.join(root, "jobs", lane, "state.json"), "w") as f:
        json.dump({"cwd": os.getcwd(), "sessionId": "session-" + lane, "state": "done" if step == "settle" else "working"}, f)
    if step == "start":
        start(lane)
    with open(launched, "a") as f:
        f.write(lane + "\n")
    print("starting…" if step == "garbled" else "backgrounded · %s · %s" % (lane, args[args.index("-n") + 1]))
else:
    with open(os.path.join(root, "calls"), "a") as f:
        f.write(" ".join(args) + "\n")
'''

# plan, extra flags, exit code, stdout, text in stderr, stop/rm calls
CASES = [
    ("start", [], 0, "a1", "", []),
    ("start", ["--model", "opus", "--effort", "high"], 0, "a1", "", []),
    ("settle start", [], 0, "a2", "a1 ended before starting", ["stop a1", "rm a1"]),
    ("hang start", [], 0, "a2", "a1 hung at start", ["stop a1", "rm a1"]),
    ("late start", [], 0, "a2", "a1 started late; a2 is a duplicate", []),
    ("garbled", [], 1, "", "could not read the lane id", []),
    ("hang hang", [], 1, "", "never started (ids: a1 a2)", []),
    ("settle settle settle settle", [], 1, "", "never started (ids: a1 a2 a3 a4)", ["stop a1", "rm a1", "stop a2", "rm a2", "stop a3", "rm a3", "stop a4", "rm a4"]),
]


def executable(path, text):
    with open(path, "w") as f:
        f.write(text)
    os.chmod(path, 0o755)


def main():
    wrong = 0
    with tempfile.TemporaryDirectory() as tmp:
        stubs = os.path.join(tmp, "bin")
        os.mkdir(stubs)
        executable(os.path.join(stubs, "claude"), "#!" + sys.executable + " -I\n" + CLAUDE)
        executable(os.path.join(stubs, "sleep"), "#!/bin/sh\n")
        repo, worktree, brief = os.path.join(tmp, "repo"), os.path.join(tmp, "wt"), os.path.join(tmp, "BRIEF.md")
        open(brief, "w").close()
        git = ["git", "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"]
        subprocess.run(["git", "init", "-q", repo], check=True)
        subprocess.run(git + ["-C", repo, "commit", "-q", "--allow-empty", "-m", "init"], check=True)
        subprocess.run(git + ["-C", repo, "worktree", "add", "-q", "-b", "lane", worktree], check=True)
        for n, (plan, flags, code, out, err, calls) in enumerate(CASES):
            config = os.path.join(tmp, "config%d" % n)
            os.mkdir(config)
            with open(os.path.join(config, "plan"), "w") as f:
                f.write(plan)
            env = dict(os.environ, PATH=stubs + os.pathsep + os.environ["PATH"], CLAUDE_CONFIG_DIR=config)
            run = subprocess.run([BASH, SCRIPT, worktree, "lane-test", brief] + flags, env=env, capture_output=True, text=True, timeout=120)
            log = os.path.join(config, "calls")
            got = (run.returncode, run.stdout.strip(), open(log).read().splitlines() if os.path.exists(log) else [])
            if got != (code, out, calls) or err not in run.stderr:
                wrong += 1
                print(f"{plan!r} {flags}: got {got}, want {(code, out, calls)} with {err!r} in stderr:\n{run.stderr}")
    version = subprocess.run([BASH, "-c", "echo $BASH_VERSION"], capture_output=True, text=True).stdout.strip()
    print(f"{len(CASES) - wrong} ok, {wrong} wrong ({BASH} {version})")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
