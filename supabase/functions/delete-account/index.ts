// Deletes the signed-in user's account, permanently.
//
// Runs on Supabase's servers because it needs the service role key, which
// must never ship in the app. Order matters: the households the user created
// are deleted first (with every row in them), then the login itself, which
// cascades their memberships in households they only joined.
import { createClient } from "npm:@supabase/supabase-js@2.49.4";

// The website calls this from the browser, which needs CORS. Only the
// site's own origins are allowed; the iPhone app sends no Origin at all.
const ALLOWED_ORIGINS = new Set([
  "https://baseline.unsecureconnection.com",
  "http://localhost:5173",
]);

const corsFor = (origin: string | null): Record<string, string> =>
  origin && ALLOWED_ORIGINS.has(origin)
    ? {
      "Access-Control-Allow-Origin": origin,
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      "Vary": "Origin",
    }
    : { "Vary": "Origin" };

Deno.serve(async (request) => {
  const cors = corsFor(request.headers.get("Origin"));
  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (request.method !== "POST") return json({ error: "Use POST." }, 405);

  const token = (request.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return json({ error: "Not signed in." }, 401);

  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } },
  );

  // Verified by the auth server itself, so a forged or expired token fails here.
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) return json({ error: "Not signed in." }, 401);
  const userId = data.user.id;

  const households = await admin.rpc("delete_owned_households", { target_user: userId });
  if (households.error) {
    console.error("delete_owned_households failed", households.error.code);
    return json({ error: "Couldn't delete your household. Nothing was deleted." }, 500);
  }

  const deleted = await admin.auth.admin.deleteUser(userId);
  if (deleted.error) {
    console.error("deleteUser failed", deleted.error.status);
    return json({ error: "Your household was deleted but your login wasn't. Please try again." }, 500);
  }

  return json({ deleted: true, households: households.data });
});
