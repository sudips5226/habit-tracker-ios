#!/usr/bin/env python3
"""The iPhone's code and the Android code sharing one Drive, phone by phone.

    python3 both.py <the built interop tool> <java class path of core and its tests>

Some phones in each made-up story run the Swift code and the others the Kotlin code, on the same
folder of sync files. At the end every phone must show exactly what it shows when all of them run
the iPhone's code.
"""
import subprocess, sys, tempfile, os
from concurrent.futures import ThreadPoolExecutor

swift, classpath = sys.argv[1], sys.argv[2]
env = dict(os.environ, JAVA_TOOL_OPTIONS="-XX:TieredStopAtLevel=1 -Xshare:auto")
java = ["java", "-cp", classpath, "app.tinystride.core.SyncScenarioKt"]

def run(who, what, folder, text=""):
    r = subprocess.run([*(java if who == "K" else [swift]), what, folder], input=text, capture_output=True, text=True, env=env)
    if r.returncode: raise SystemExit(f"{who} {what}: {r.stderr[-2000:]}")
    return r.stdout

def play(lines, cast, upto=None):
    with tempfile.TemporaryDirectory() as root:
        block, who = [], None
        def flush():
            if block: run(who, "act", root, "\n".join(block) + "\n")
        for i, line in enumerate(lines[:upto]):
            w = cast[int(line[0])]
            if w != who: flush(); block, who = [], w
            block.append(f"{i}\t{line}")
        flush()
        a, b = run("S", "show", root), run("K", "show", root)
        if a != b: raise SystemExit(f"The two codes read the same phone differently:\n{a}\n{b}")
        return a

def check(job):
    seed, phones, rough, cast = job
    lines = subprocess.run([swift, "story", f"{seed}-60-{phones}-{int(rough)}"], capture_output=True, text=True, check=True).stdout.split("\n")[:-1]
    want, got = play(lines, "S" * 3), play(lines, cast)
    if want == got: return True
    print(f"story {seed} with {cast} ends differently")
    for n in range(1, len(lines) + 1):
        x, y = play(lines, "S" * 3, n), play(lines, cast, n)
        if x != y:
            print("\n".join(lines[:n]))
            print("\n".join(l for l in x.split("\n") if l not in y.split("\n")), "\n---\n" + "\n".join(l for l in y.split("\n") if l not in x.split("\n")))
            break
    return False

if __name__ == "__main__":
    jobs = [(900 + n, 2 + n % 2, n % 4 > 1, ["SKS", "KSK", "KKS", "SKK"][n // 2 % 4]) for n in range(int(sys.argv[3]) if len(sys.argv) > 3 else 24)]
    with ThreadPoolExecutor(os.cpu_count()) as pool: ok = list(pool.map(check, jobs))
    print(f"{sum(ok)} of {len(ok)} stories end the same with both codes on one Drive")
    sys.exit(not all(ok))
