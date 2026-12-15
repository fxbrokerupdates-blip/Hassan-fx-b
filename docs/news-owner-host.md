# Owner-controlled candidate worker (optional, disabled by default)

The existing Python runner works on standard CPython with outbound HTTPS, DNS resolution and certificate validation. Use an already-owned, continuously available PC/VM on an authorized internet connection. Do not use a public-repository self-hosted Actions runner.

1. Clone the development branch at the reviewed revision. Install Python 3.11+.
2. Locally create a random 32-byte token using Python secrets.token_hex(32). Keep it in your OS credential store or a private environment variable; never commit or paste it into chat. Compute its SHA-256 hex digest locally.
3. In the isolated Supabase project SQL editor, as the owner, execute:
   UPDATE fx_news_evidence.edge_config SET probe_host_hash = '<64-character SHA256 digest>' WHERE singleton;
   Only the digest is stored in the database. Do not change the shared collector token.
4. Run python scripts/news_candidate_runner.py with FX_NEWS_HOST_TOKEN set from the private credential. Run this under Windows Task Scheduler or cron every 15 minutes, with overlap disabled, and verify actual results in candidate_probes. No extra subscription is required on a machine you already own; electricity/network availability is the owner's responsibility.
5. Pause this worker immediately by setting probe_host_hash=NULL. The server enforces a 15-minute claim cooldown and maximum 2,000 claimed candidates per UTC day. Existing queue leases, TLS and robots controls remain.
6. This setup targets the isolated project only. Production migration and promotion require the existing backup/restore gate.
