# DNS Resolution Chain

How a DNS query travels from a VM to the root DNS servers and back.

## What is DNS?

DNS (Domain Name System) is the internet's phone book. When you type "github.com" in your browser, DNS translates that name into an IP address (like `140.82.121.4`). Without DNS, you'd need to remember IP addresses for every website.

## The Full Chain

```
┌─────────┐     ┌───────┐     ┌─────────┐     ┌─────────┐     ┌──────┐
│  VM App  │────▶│ SLIRP │────▶│ Pi-hole │────▶│ Unbound │────▶│ Root │
│          │     │       │     │         │     │         │     │ DNS  │
│ curl     │     │10.0.2 │     │ :53     │     │ :53530  │     │      │
│ github.c │     │   .3  │     │         │     │         │     │      │
└─────────┘     └───────┘     └─────────┘     └─────────┘     └──────┘
```

### Step by Step

1. **VM Application** makes a DNS query: "What's the IP for github.com?"

2. **SLIRP** (10.0.2.3) intercepts the query. SLIRP is configured to forward DNS to the host. It sends the query to the host's DNS listener.

3. **Pi-hole** (127.0.0.1:53) receives the query. It checks its block lists:
   - Is `github.com` in the ad/tracker/malware block list? → No
   - Is it in the allow list? → Not needed
   - Pi-hole checks its cache. If cached, returns immediately.
   - If not cached, forwards to the upstream DNS resolver.

4. **Unbound** (127.0.0.1:53530) receives the query. It performs a full recursive resolution:
   - Asks the root servers: "Who handles .com?"
   - Asks the .com servers: "Who handles github.com?"
   - Asks GitHub's nameservers: "What's the IP for github.com?"
   - Validates the response with DNSSEC (confirms it's authentic)
   - Caches the result
   - Returns `140.82.121.4` to Pi-hole

5. **Pi-hole** caches the result and returns it to the VM through SLIRP.

6. **VM Application** connects to `140.82.121.4`.

## Why Unbound Instead of Your ISP's DNS?

| | ISP DNS | Unbound |
|---|---------|---------|
| Privacy | Your ISP sees every website you visit | No one sees your queries — you ask root servers directly |
| Security | No DNS validation (susceptible to spoofing) | DNSSEC validates every response |
| Speed | First lookup is fast, but results may not be cached well | Slower first lookup, but excellent caching |
| Censorship | ISP can block domains | No one can block your queries |

## Why Pi-hole in Front of Unbound?

Pi-hole sits in front of Unbound to filter queries:

```
All DNS queries
    │
    ├── Ad/tracker/malware domain? → BLOCKED (return 0.0.0.0)
    │
    └── Legitimate domain? → Forward to Unbound → Root servers
```

Without Pi-hole, every query would go to Unbound. With Pi-hole, about 20-30% of queries are blocked before they reach the internet.

## How Caching Works

Each level caches results:

| Level | Cache Duration | Benefit |
|-------|---------------|---------|
| VM OS | Per-TTL | Repeated lookups are instant |
| Pi-hole | Up to 1 hour | All VMs share the cache |
| Unbound | Per-TTL | All host apps share the cache |

The first query for a domain takes about 50-100ms (recursive resolution). Subsequent queries take <5ms (cached).

## Common Failure Modes

| Symptom | Likely Cause | Fix |
|---------|-------------|-----|
| VM can't resolve any names | Pi-hole container down | `podman start pihole` |
| VM can resolve by IP but not name | DNS chain broken | Check Pi-hole + Unbound |
| Some domains work, others don't | DNSSEC validation failure | Check Unbound logs |
| Very slow DNS (seconds) | Unbound can't reach root servers | Check host internet |
| Pi-hole admin page shows queries but VMs can't resolve | SLIRP not forwarding to Pi-hole | Check VM DNS is 10.0.2.3 |

## Testing the Chain

```bash
# Test Pi-hole (from host)
nslookup github.com 127.0.0.1

# Test Unbound (from host)
nslookup github.com 127.0.0.1 -port=53530

# Test from VM
nslookup github.com

# Test with verbose output
dig @127.0.0.1 github.com
dig @127.0.0.1 -p 53530 github.com
```
