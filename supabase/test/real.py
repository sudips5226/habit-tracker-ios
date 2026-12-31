"""Asks the app's real Supabase project, with only the public key from the app, whether it's set up right. Changes nothing."""
import json, pathlib, re, sys, urllib.error, urllib.request

source = (pathlib.Path(__file__).parents[2] / "Packages/HabitCore/Sources/HabitCore/SyncServer.swift").read_text()
url, key = re.search(r'https://[a-z]+\.supabase\.co', source)[0], re.search(r'sb_publishable_\w+', source)[0]


def ask(method, path, body=None):
    r = urllib.request.Request(url + path, method=method, data=body, headers={"apikey": key, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(r, timeout=20) as a: return a.status, a.read().decode()
    except urllib.error.HTTPError as e: return e.code, e.read().decode()


code, text = ask("GET", "/auth/v1/settings")
s = json.loads(text)
print("Sign-ins switched on:", [k for k, v in s["external"].items() if v is True], "| new accounts allowed:", not s["disable_signup"])
for name, want in (("google", True), ("apple", True), ("email", False), ("phone", False), ("anonymous_users", False)):
    if s["external"].get(name, False) != want: print(f"  still to do: {name} should be {'on' if want else 'off'}")
bad = 0
for method, path, body in (("GET", "/rest/v1/sync_files?select=*", None), ("POST", "/rest/v1/sync_files", b'{"device":"aaaaaaaaaaaa","part":"main","hash":"x","body":"x"}'),
                           ("DELETE", "/rest/v1/sync_files?part=eq.main", None), ("POST", "/rest/v1/rpc/delete_my_account", b"{}")):
    code, text = ask(method, path, body)
    ok = code in (401, 403, 404)
    bad += not ok
    print("ok   " if ok else "WRONG", method, path, "without an account:", code, text[:150])
sys.exit(bad > 0)
