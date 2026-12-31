# Baseline on the web

The family ledger in a browser, at unsecureconnection.com. It reads and writes
the same Supabase database as the iPhone app, so changes made on one appear on
the other.

- `src/domain/` is a port of the app's calculations (`Baseline/Domain`), with
  tests that mirror the app's. Figures on the web must match the phones.
- `src/data/` loads the household's ledger through PostgREST; row-level
  security decides what each person can see.
- No server code. Cloudflare serves the built files (`wrangler.jsonc`) with the
  security headers in `public/_headers`.

Commands, from this folder: `npm install`, then `npm test` (runs in UTC and in
America/Chicago), `npm run build`, and the dev server (`npm run dev`, on
http://localhost:5173).
