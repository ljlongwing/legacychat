#!/usr/bin/env python3
"""Tells LegacyChat two things about each person's bridges that it can't see itself:

- which networks are connected, for the red dot on a signed-out network
- the phone numbers of Google Messages and Google Voice contacts

Both go into that person's own Matrix account data, only when they changed.
Run it every 2 minutes from cron, on the Docker host of the homeserver and the
mautrix bridges (bridgev2, PostgreSQL). Needs python3-yaml. Settings, from the
environment:

  AS_TOKEN      the double puppeting appservice's as_token
  MATRIX_URL    the homeserver as this script reaches it (http://127.0.0.1:8008)
  BRIDGES_DIR   has <bridge>/config.yaml for each bridge (/opt/matrix)
  CONTAINER     a bridge's container name, {} is the bridge (matrix-{}-1)
  DB_CONTAINER  the PostgreSQL container (matrix-postgres-1)
  DB_USER       (postgres)
  DB_NAME       a bridge's database, {} is the bridge (mautrix_{})
  STATE_FILE    what was sent before (/var/lib/legacychat-bridge-info.json)

--dry-run prints what would be sent, without the numbers.
"""
import glob, hashlib, json, os, pathlib, subprocess, sys, urllib.parse, urllib.request
import yaml

env = os.environ.get
HS = env("MATRIX_URL", "http://127.0.0.1:8008")
STATE = pathlib.Path(env("STATE_FILE", "/var/lib/legacychat-bridge-info.json"))
OK = {"CONNECTED", "CONNECTING", "BACKFILLING", "STARTING"}


def sql(bridge, query):
    r = subprocess.run(
        ["docker", "exec", env("DB_CONTAINER", "matrix-postgres-1"), "psql", "-U", env("DB_USER", "postgres"),
         "-d", env("DB_NAME", "mautrix_{}").format(bridge), "-At", "-F", "\t", "-c", query],
        capture_output=True, text=True, check=True)
    return [line.split("\t") for line in r.stdout.splitlines()]


def running_bridges():
    """(bridge, address, provisioning secret, config) of each running bridge."""
    for path in sorted(glob.glob(env("BRIDGES_DIR", "/opt/matrix") + "/*/config.yaml")):
        bridge = os.path.basename(os.path.dirname(path))
        cfg = yaml.safe_load(open(path)) or {}
        secret = (cfg.get("provisioning") or {}).get("shared_secret")
        port = (cfg.get("appservice") or {}).get("port")
        ip = subprocess.run(
            ["docker", "inspect", "-f", "{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}",
             env("CONTAINER", "matrix-{}-1").format(bridge)], capture_output=True, text=True).stdout.split()
        if secret and port and ip:
            yield bridge, f"http://{ip[0]}:{port}", secret, cfg


def login_state(bridge, url, secret, user):
    try:
        req = urllib.request.Request(
            f"{url}/_matrix/provision/v3/whoami?user_id={urllib.parse.quote(user)}",
            headers={"Authorization": f"Bearer {secret}"})
        d = json.load(urllib.request.urlopen(req, timeout=15))
    except Exception as e:  # a bridge that is down deserves the red dot too
        return {"network": bridge, "state": "UNREACHABLE", "error": type(e).__name__}
    logins = d.get("logins") or []
    if not logins:
        return None
    bad = [l for l in logins if l["state"].get("state_event") not in OK]
    worst = (bad or logins)[0]["state"]
    return {"network": (d.get("network") or {}).get("displayname") or bridge,
            "state": worst.get("state_event"), "error": worst.get("error", ""),
            # The sidebar icons that get the dot.
            "spaces": sorted({l["space_room"] for l in (bad or logins) if l.get("space_room")})}


def contact_numbers(bridge, cfg):
    """{user: {contact's Matrix ID: number}}, each person only their own contacts."""
    if bridge == "gmessages":  # contact IDs start with their login's number
        rows = sql(bridge, "select l.user_mxid, g.id, g.metadata->>'phone' from ghost g join user_login l"
                           " on split_part(g.id, '.', 1) = l.metadata->>'id_prefix'"
                           " where coalesce(g.metadata->>'phone', '') <> ''")
    elif bridge == "gvoice":  # doesn't say whose contact it is: only safe with one person
        rows = sql(bridge, "select u.mxid, g.id, g.metadata->>'phone' from ghost g,"
                           " (select min(user_mxid) mxid from user_login having count(distinct user_mxid) = 1) u"
                           " where coalesce(g.metadata->>'phone', '') <> ''")
    else:
        return {}
    out = {}
    template = cfg["appservice"]["username_template"]
    for user, ghost, phone in rows:
        out.setdefault(user, {})[f"@{template.replace('{{.}}', ghost)}:{cfg['homeserver']['domain']}"] = phone
    return out


def main():
    dry = "--dry-run" in sys.argv
    old = json.loads(STATE.read_text()) if STATE.exists() else {}
    last, sent = old.get("states", {}), old.get("sent", {})
    states, numbers = {}, {}
    for bridge, url, secret, cfg in running_bridges():
        for (user,) in sql(bridge, "select distinct user_mxid from user_login"):
            if st := login_state(bridge, url, secret, user):
                states.setdefault(user, {})[bridge] = st
        for user, found in contact_numbers(bridge, cfg).items():
            numbers.setdefault(user, {}).update(found)
    if not states:
        sys.exit("no bridge answered, nothing sent")

    seen = {u: {b: s["state"] for b, s in m.items()} for u, m in states.items()}
    for user, bridges in states.items():
        for bridge, st in bridges.items():
            # Reconnects take seconds: report one only if it lasts until the next run.
            if st["state"] == "TRANSIENT_DISCONNECT" and last.get(user, {}).get(bridge) != st["state"]:
                st["state"] = "CONNECTING"

    for kind, data in (("bridge_states", states), ("phone_numbers", numbers)):
        # Someone whose last network is gone still has an old list to clear.
        gone = {k.split(" ", 1)[1] for k in sent if k.startswith(kind + " ")} - data.keys()
        for user in sorted(data.keys() | gone):
            content = data.get(user, {})
            body = json.dumps(content, sort_keys=True).encode()
            digest = hashlib.sha256(body).hexdigest()
            if sent.get(f"{kind} {user}") == digest:
                continue
            if dry:
                print(kind, user, seen.get(user) if kind == "bridge_states" else f"{len(content)} numbers")
                continue
            u = urllib.parse.quote(user)
            urllib.request.urlopen(urllib.request.Request(
                f"{HS}/_matrix/client/v3/user/{u}/account_data/tech.mylegacy.{kind}?user_id={u}", data=body,
                method="PUT", headers={"Authorization": f"Bearer {os.environ['AS_TOKEN']}",
                                       "Content-Type": "application/json"}), timeout=30).read()
            sent[f"{kind} {user}"] = digest
    if not dry:
        STATE.write_text(json.dumps({"states": seen, "sent": sent}))


if __name__ == "__main__":
    main()
