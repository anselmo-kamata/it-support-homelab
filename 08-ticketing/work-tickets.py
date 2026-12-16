"""Works the lab tickets as the agent would in the staff panel: internal note with the diagnosis,
reply to the user, ticket closed. Uses the normal staff web forms (same as clicking in /scp).
Run inside WSL: sudo ADMINPASS=... python3 work-tickets.py"""
import http.cookiejar, json, os, pathlib, re, subprocess, urllib.parse, urllib.request

BASE = "http://127.0.0.1:8080/helpdesk/scp/"
jar = http.cookiejar.CookieJar()
web = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))

def get(path):
    return web.open(BASE + path).read().decode("utf-8", "replace")

def post(path, fields):
    return web.open(BASE + path, urllib.parse.urlencode(fields).encode()).read().decode("utf-8", "replace")

def csrf(html):
    return re.search(r'name="__CSRFToken__" value="([^"]+)"', html).group(1)

page = get("login.php")
page = post("login.php", {"__CSRFToken__": csrf(page), "do": "scplogin", "userid": "akamata", "passwd": os.environ["ADMINPASS"]})
assert "logout" in page.lower(), "staff login failed"

def ticket_ids():
    out = subprocess.run(["mysql", "-N", "osticket", "-e",
        "SELECT t.ticket_id, c.subject FROM ost_ticket t JOIN ost_ticket__cdata c USING(ticket_id)"],
        capture_output=True, text=True, check=True).stdout
    return {m.group(2): int(m.group(1)) for m in re.finditer(r"^(\d+)\t\[([A-Z]+-\d+)\]", out, re.M)}

def form_fields(html, form_id):
    """Hidden/default values of one form on the page, so the post matches what the browser sends."""
    body = re.search(rf'<form[^>]*id="{form_id}"[^>]*>(.*?)</form>', html, re.S).group(1)
    return {m.group(1): m.group(2) for m in re.finditer(r'<input[^>]*type="hidden"[^>]*name="([^"]+)"[^>]*value="([^"]*)"', body)}

def submit(tid, form_id, extra):
    page = get(f"tickets.php?id={tid}")
    fields = form_fields(page, form_id) | extra
    # The staff UI takes an edit lock before posting (so two agents don't answer the same ticket)
    req = urllib.request.Request(BASE + f"ajax.php/lock/ticket/{tid}", data=b"",
                                 headers={"X-CSRFToken": csrf(page), "X-Requested-With": "XMLHttpRequest"})
    fields["lockCode"] = json.loads(web.open(req).read())["code"]
    result = post(f"tickets.php?id={tid}", fields)
    err = re.search(r'id="msg_error"[^>]*>(.*?)<', result, re.S)
    if err:
        raise SystemExit(f"{form_id} on ticket {tid}: {err.group(1).strip()}")

ids = ticket_ids()
for t in json.loads(pathlib.Path(__file__).with_name("tickets.json").read_text(encoding="utf-8")):
    tid = ids[t["id"]]
    submit(tid, "note", {"title": "Diagnosis and fix", "note": t["note"] + f"\n\nEvidence: {t['evidence']}", "note_status_id": 1})
    submit(tid, "reply", {"response": t["reply"], "reply_status_id": 3, "signature": "none", "reply-to": "all"})
    print(t["id"], "noted, replied, closed")

print(subprocess.run(["mysql", "osticket", "-e",
    "SELECT t.number, s.name AS status, c.subject, (SELECT COUNT(*) FROM ost_thread_entry e JOIN ost_thread th ON th.id=e.thread_id "
    "WHERE th.object_id=t.ticket_id AND th.object_type='T') AS entries FROM ost_ticket t "
    "JOIN ost_ticket_status s ON s.id=t.status_id JOIN ost_ticket__cdata c USING(ticket_id) ORDER BY c.subject"],
    capture_output=True, text=True).stdout)
