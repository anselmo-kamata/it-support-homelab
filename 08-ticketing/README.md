# 08 · Ticketing (osTicket)

The service desk for the lab: osTicket 1.18 on Ubuntu (Apache + MariaDB + PHP 8.3), reachable at `http://localhost:8080/helpdesk`.
Every incident in this repository is logged here the way a real L1/L2 queue works: the user's words, an internal note with the diagnosis, a plain-language reply, then the ticket is closed.

![Closed queue](screenshots/osticket-closed-queue.png)

## One ticket, start to finish

![Ticket thread](screenshots/osticket-ticket-thread.png)

1. **User message** in their own words, no technical detail ("Yesterday it worked").
2. **Internal note** (yellow, agents only): what I checked, the cause, the fix, how I verified it, and a link to the command output.
3. **Reply to the user** (orange): what changed and what they need to do, without jargon.
4. **Closed** with a timestamp, so response and resolution times can be measured against the SLA.

## How it is built

| File | Purpose |
|---|---|
| `install-osticket.sh` | Apache on port 8080 (nginx keeps port 80 for the intranet), MariaDB database and user, osTicket files |
| `configure-osticket.sh` | Runs the web installer unattended, then locks the config file and removes `/setup` (osTicket's own hardening step) |
| `tickets.json` | The tickets: user message, internal note, reply, evidence file |
| `load-tickets.py` | Opens them through the osTicket REST API (`/api/http.php/tickets.json`) with an API key limited to 127.0.0.1 |
| `work-tickets.py` | Adds the note and the reply and closes each ticket through the normal agent forms, including the edit lock osTicket uses so two agents don't answer the same ticket |

Passwords are generated per install and kept in a local file that is not part of the repository.

## Writing tickets

The rules I follow in the notes and replies:
- The note is for the next agent: someone who has never seen the ticket should be able to repeat the fix from it.
- The reply is for the user: what happened in one sentence, what they need to do, and how to come back if it isn't fixed.
- Never ask for or repeat a password in a ticket.
- Identity is verified before any account change (callback to the number on file).
