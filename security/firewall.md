# Firewall

The Pi runs about 20 containers on my home network, but there's no open port to the internet. This is how that works.

## Who can get in? And how?

| Who | How | Open port? |
|---|---|---|
| Anyone using the public apps | Cloudflare tunnel. `cloudflared` connects out to Cloudflare, and Cloudflare sends requests back through it to `127.0.0.1:<PORT#>` | No |
| Me (private apps, admin stuff) | Tailscale → Caddy or `tailscale serve` | Only on Tailscale |

## UFW

```
Default: deny (incoming), allow (outgoing), deny (routed)
```

What's allowed in:

- **SSH:** Tailscale. Never from anywhere else.
- **HTTP/HTTPS (<PORT#>, <PORT#>):** Tailscale only, for Caddy.
- **SMB:** Tailscale only.
- **DNS (<PORT#>):** Tailscale only. I use split DNS so my private hostnames point to the Pi when I'm on the VPN.

Everything else gets dropped.

## Imporant note: Docker ignores UFW

This caught me off guard.

When a container publishes a port (like `ports: "<PORT#>:<PORT#>"`), Docker adds its own iptables rules for it. That traffic goes through the FORWARD chain, but UFW's rules are on the INPUT chain, so UFW never even sees it. `ufw deny <PORT#>` does nothing, and anything published on `0.0.0.0` is reachable from the LAN (or the internet, if your router forwards it), even though `ufw status` says it's blocked.

I fixed it two ways:

1. **Bind to localhost.** Pretty much every service is published as `127.0.0.1:<PORT#>:<PORT#>`. The only things that need to reach them are the tunnel and Caddy, and both run on the Pi. Databases and caches don't publish anything, they're only reachable inside their own stack's Docker network.

2. **A `DOCKER-USER` rule as a backup.** Docker checks this chain before its own rules and never overwrites it. Mine basically says:
   - Let through anything that's part of a connection that's already open (so containers can still make requests out and get the replies back)
   - Drop any new connection coming in on ethernet or wifi that's headed for a container
   - Send everything else (localhost, Tailscale) on to Docker's normal rules

   So if I mess up later and publish something on `0.0.0.0`, it's still only reachable from the Pi and over Tailscale, not from my LAN or the internet.

## Miscellaneous

- **SSH:** keys only (passwords off), no root login, `MaxAuthTries 3` and fail2ban.
- **Separate Docker networks:** each Compose stack gets its own, so if one app got hacked it couldn't reach another app's database.
- **Caddy IP check:** Caddy also drops any request that isn't from a Tailscale IP, just in case I ever mess up the firewall.
