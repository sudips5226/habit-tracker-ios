"""Tries to break into another person's data on the local copy (./start.sh first). Exits 1 if anything works that shouldn't."""
import json, subprocess, sys, urllib.request, urllib.error, os, uuid

BASE = "http://127.0.0.1:54321"
DOCKER = os.environ.get("DOCKER", "docker").split()
bad = 0


def call(method, path, body=None, token=None, **headers):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(BASE + path, data=data, method=method)
    req.add_header("apikey", "test")
    if data is not None: req.add_header("Content-Type", "application/json")
    if token: req.add_header("Authorization", "Bearer " + token)
    for k, v in headers.items(): req.add_header(k.replace("_", "-"), v)
    try:
        with urllib.request.urlopen(req) as r: code, text = r.status, r.read().decode()
    except urllib.error.HTTPError as e: code, text = e.code, e.read().decode()
    try: return code, json.loads(text) if text else None
    except ValueError: return code, text


def sql(q):
    return subprocess.run(DOCKER + ["exec", "-i", "ts-db", "psql", "-At", "-h", "127.0.0.1", "-U", "postgres", "-d", "postgres", "-c", q],
                          capture_output=True, text=True, check=True).stdout.strip()


def ok(what, passed, got=None):
    global bad
    print(("ok    " if passed else "WRONG ") + what + ("" if passed else f"  got {got}"))
    bad += not passed


def person():
    code, s = call("POST", "/auth/v1/signup", {"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "test-only-password"})
    assert code == 200, s
    return s["access_token"], s["user"]["id"], s["refresh_token"]


T = "/rest/v1/sync_files"
UP = {"Prefer": "resolution=merge-duplicates,return=minimal"}
row = lambda device="aaaaaaaaaaaa", part="main", body="mine", **more: dict(device=device, part=part, hash="h", body=body, **more)
a, a_id, a_refresh = person()
b, b_id, _ = person()

code, r = call("POST", T, [row()], a, **UP); ok("own row saved", code in (200, 201), (code, r))
code, r = call("POST", T, [row(body="mine again")], a, **UP); ok("own row replaced", code in (200, 201), (code, r))
code, r = call("GET", T + "?select=body", token=a); ok("own row read", r == [{"body": "mine again"}], r)

code, r = call("GET", T + "?select=*", token=b); ok("second account sees nothing", r == [], r)
code, r = call("GET", T + f"?select=*&user_id=eq.{a_id}", token=b); ok("second account asks for the first by id: nothing", r == [], r)
code, r = call("PATCH", T + f"?user_id=eq.{a_id}", {"body": "x"}, b, Prefer="return=representation"); ok("second account can't change it", r == [] or code >= 400, (code, r))
code, r = call("DELETE", T + f"?user_id=eq.{a_id}", token=b, Prefer="return=representation"); ok("second account can't delete it", r == [] or code >= 400, (code, r))
code, r = call("POST", T, [row(user_id=a_id, part="2026-01")], b); ok("second account can't add a row for the first", code in (401, 403), (code, r))
code, r = call("POST", T, [row(user_id=a_id)], b, **UP); ok("second account can't replace the first's row", code in (401, 403), (code, r))
call("POST", T, [row(body="b's")], b, **UP)
code, r = call("PATCH", T + "?part=eq.main", {"user_id": a_id, "part": "2026-02"}, b); ok("second account can't hand its row over", code in (401, 403), (code, r))
for method, body in (("GET", None), ("POST", [row(user_id=a_id)]), ("PATCH", {"body": "x"}), ("DELETE", None)):
    code, r = call(method, T + ("" if method == "POST" else "?user_id=not.is.null"), body); ok(f"no account: {method} refused", code in (401, 403), (code, r))
code, r = call("POST", "/rest/v1/rpc/delete_my_account", {}); ok("no account: delete refused", code in (401, 403, 404), (code, r))
code, r = call("GET", T, token=a[:-6] + "AAAAAA"); ok("a made-up sign-in is refused", code == 401, (code, r))
code, r = call("GET", T + "?select=body", token=a); ok("first account's row is untouched", r == [{"body": "mine again"}], r)
ok("only sync_files is open to apps", sql("select string_agg(distinct table_name, ',') from information_schema.role_table_grants where table_schema='public' and grantee in ('anon','authenticated','PUBLIC')") == "sync_files")

code, r = call("POST", T, [row(device="../../etc")], a); ok("odd device name refused", code == 400, (code, r))
code, r = call("POST", T, [row(part="photos")], a); ok("odd part refused", code == 400, (code, r))
code, r = call("POST", T, [row(part="2026-03", body="x" * 2000001)], a); ok("too big a row refused", code == 400, (code, r))
codes = [call("POST", T, [row(part=f"20{i // 12 + 10}-{i % 12 + 1:02}", body="x" * 1999000)], a, **UP)[0] for i in range(22)]
ok("an account can't fill the server", codes[:19] == [201] * 19 and codes[-1] >= 400, codes)

code, r = call("POST", "/auth/v1/logout?scope=local", token=b); ok("sign out", code == 204, (code, r))
ok("signing out keeps the synced copy", sql(f"select count(*) from public.sync_files where user_id='{b_id}'") == "1")

code, r = call("POST", "/rest/v1/rpc/delete_my_account", {}, a); ok("account deleted", code in (200, 204), (code, r))
ok("its rows are gone", sql(f"select count(*) from public.sync_files where user_id='{a_id}'") == "0")
left = sql(f"select (select count(*) from auth.users where id='{a_id}') + (select count(*) from auth.identities where user_id='{a_id}') + (select count(*) from auth.sessions where user_id='{a_id}')")
ok("its sign-in is gone", left == "0", left)
code, r = call("POST", "/auth/v1/token?grant_type=refresh_token", {"refresh_token": a_refresh}); ok("the deleted account can't come back", code >= 400, (code, r))
code, r = call("POST", T, [row()], a, **UP); ok("a phone still signed in can't write either", code >= 400, (code, r))
ok("the other account is still there", sql(f"select count(*) from auth.users where id='{b_id}'") == "1")
sys.exit(1 if bad else 0)
