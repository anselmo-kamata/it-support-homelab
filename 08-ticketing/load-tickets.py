"""Creates the lab tickets in osTicket through its REST API (POST /api/tickets.json).
Run inside the WSL box: sudo python3 load-tickets.py
The API key is created for 127.0.0.1 only."""
import json, secrets, subprocess, urllib.request, pathlib

key = secrets.token_hex(16).upper()
subprocess.run(["mysql", "osticket", "-e",
    "DELETE FROM ost_api_key WHERE notes='lab loader';"
    f"INSERT INTO ost_api_key (isactive,ipaddr,apikey,can_create_tickets,can_exec_cron,notes,updated,created) "
    f"VALUES (1,'127.0.0.1','{key}',1,0,'lab loader',NOW(),NOW());"], check=True)

tickets = json.loads(pathlib.Path(__file__).with_name("tickets.json").read_text(encoding="utf-8"))
for t in tickets:
    first, _, last = t["from"].partition(".")
    body = {
        "alert": False, "autorespond": False, "source": "API",
        "name": f"{first.title()} {last.title()}".strip(),
        "email": f'{t["from"]}@example.com',
        "subject": f'[{t["id"]}] {t["subject"]}',
        "message": f'data:text/plain;charset=utf-8,{t["message"]}',
        "ip": "127.0.0.1",
    }
    req = urllib.request.Request("http://127.0.0.1:8080/helpdesk/api/http.php/tickets.json",
        data=json.dumps(body).encode(), headers={"X-API-Key": key, "Content-Type": "application/json"})
    with urllib.request.urlopen(req) as r:
        print(t["id"], "-> osTicket #", r.read().decode().strip())
