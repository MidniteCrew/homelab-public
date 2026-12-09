# Homelab

My Raspberry Pi 5 setup. It runs my own cloud storage, photo backup, n8n, an RSS reader, monitoring and a few web apps I made, about 20 containers total. Nothing is port forwarded on my router. Public stuff goes through a Cloudflare tunnel and everything else is only reachable over Tailscale. My own apps auto deploy from Github Actions to a runner on the Pi.

This repo is a scrubbed copy of my real configs to show the general architecture and setup. All sensitive info has been swapped out for placeholders.

## Hardware

- Raspberry Pi 5, 16 GB RAM
- microSD for the OS, 2 TB USB SSD for Docker and all the app data
- Debian 13 with the Raspberry Pi kernel
- Docker + Compose v2, everything set to `restart: unless-stopped`

## What's running

| Stack | What it is | Access |
|---|---|---|
| [`nextcloud`](stacks/nextcloud) | My own Google Drive (+ MariaDB) | Cloudflare tunnel |
| [`immich`](stacks/immich) | My own Google Photos, with face recognition and image search (+ Postgres, Redis) | Cloudflare tunnel |
| [`n8n`](stacks/n8n) | Automations, similar to Zapier | Cloudflare tunnel |
| [`freshrss`](stacks/freshrss) | RSS reader | Cloudflare tunnel |
| [`uptime-kuma`](stacks/uptime-kuma) | Tells me when something goes down | VPN only |
| [`ntfy`](stacks/ntfy) | Sends alerts to my phone | VPN only |
| [`caddy`](stacks/caddy) | Reverse proxy for the private apps | VPN only |
| My apps | 3 web apps I made (Node.js and Python) | VPN only |

## How it's set up

```
                 Internet                                 My devices
                    │                                         │
          Cloudflare edge (TLS)                     Tailscale (WireGuard VPN)
                    │  outbound-only tunnel                   │
                    ▼                                         ▼
 ┌──────────────── Raspberry Pi ────────────────────────────────────────────┐
 │  cloudflared ──► 127.0.0.1:<PORT#> (public apps)                         │
 │                                                                          │
 │  Caddy (:<PORT#> on VPN iface) ──► 127.0.0.1:<PORT#> (private apps)      │
 │  tailscale serve ───────────► 127.0.0.1:<PORT#> (Kuma, ntfy)             │
 │                                                                          │
 │  Each Compose stack on its own Docker bridge network;                    │
 │  databases/caches publish no ports at all.                               │
 └──────────────────────────────────────────────────────────────────────────┘
```

- Public apps go through a Cloudflare tunnel. `cloudflared` on the Pi connects out to Cloudflare, so I don't have to open any ports on my router. Cloudflare handles HTTPS too.
- Private apps are only reachable over Tailscale. Caddy sits in front of them and only lets in Tailscale IPs. It gets its certs straight from Tailscale (or uses its own internal CA). Uptime Kuma and ntfy just use `tailscale serve`.
- Every container is bound to 127.0.0.1, so the only way in is through the tunnel or the VPN. Learn more here: [security/firewall.md](security/firewall.md).

## Deploys

My three apps each have their own repo with the same workflow (template is in [`deploy/`](deploy)):

1. I push to `main` (kicks off Github Actions).
2. A `check` job runs on Github's runners. It does some basic syntax checks, builds the Docker image, starts it and hits a couple of endpoints to make sure it actually works.
3. If that passes, a `deploy` job runs on a self-hosted runner on the Pi. It runs [`deploy.sh`](deploy/deploy.sh), which backs up the database, pulls, rebuilds the container and waits up to 60 seconds for the healthcheck. If it doesn't come up healthy the job fails and prints the logs.
4. Only one deploy can run at a time (`concurrency: deploy`).

I went with a self-hosted runner so Github never needs SSH access to the Pi. The runner connects out to Github and grabs jobs on its own. Images get built right on the Pi too, so I don't need a registry.

## Security

- UFW blocks everything by default. SSH, web, SMB and DNS are only open on Tailscale.
- Docker ignores UFW (more on that below), so there's also a `DOCKER-USER` rule, and everything binds to localhost.
- SSH is key only, no root login, `MaxAuthTries 3` (+ fail2ban).
- Each stack has its own Docker network and databases don't publish any ports.
- Secrets live in `.env` files that never get committed (each stack has a `.env.example`).

## Monitoring

- Uptime Kuma checks each app locally every minute and the public URLs every 5 minutes. It also keeps an eye on cert expiry and the SSH/SMB ports.
- A cron script runs every 5 minutes and checks disk space on both drives, CPU temp and free memory. If something's off it pings me once, again every 6 hours if it's still a problem, and once more when it's fixed.
- All alerts go to ntfy, which pushes them to my phone.

## Things I learned

1. **Set up monitoring.** This was key. When I first started I didn't know tools like Uptime Kuma existed, so I just deployed everything and hoped it worked. Then I kept running into errors when I tried to use my services from my phone. The first big one was the power supply: it was undervolting the Pi, so it would crash whenever I hit it with too many requests. After that I wanted an easy way to actually know when something was down, instead of finding out when I went to use it and it just didn't work. That's how I found Uptime Kuma.

2. **Docker ignores UFW.** When a container publishes a port, Docker adds its own iptables rules that skip UFW completely (if only the ports are defined in the config file). `ufw status` said everything was blocked, but containers on `0.0.0.0` were still reachable from my LAN. I fixed it by binding everything to 127.0.0.1 and adding a `DOCKER-USER` rule that drops new connections coming in on ethernet or wifi. Docker doesn't touch that chain, so it sticks. More in [security/firewall.md](security/firewall.md).

3. **Old proxy configs came back to bite me.** After moving the public apps to the Cloudflare tunnel I forgot to remove their old Caddy entries. Since <PORT#>/<PORT#> weren't open to the internet anymore, Caddy kept failing to renew Let's Encrypt certs for them, hundreds of times a week. I only found out because disk usage kept going up, and when I went looking the Caddy logs were full of failed renewals. Now each hostname is only set up in one place.

4. **Certs I copied by hand expired.** I had manually copied a Tailscale cert into the Caddy config and it expired a few months later. Now Caddy grabs and renews Tailscale certs itself (`TS_PERMIT_CERT_UID`). Annoyingly, just reloading Caddy kept serving the old cert, I had to fully restart it.

5. **`docker compose up -d` working doesn't mean the app works.** It returns 0 even if the container is stuck crash looping. That's why `deploy.sh` waits on the healthcheck.

6. **Test the actual image.** Building and running the real Docker image in CI catches more than simple syntax checks.

## What's in this repo

Each folder in `stacks/` has a `docker-compose.yml` and a `.env.example`. The deploy workflow and script are in `deploy/`, and the firewall setup is in `security/`.
