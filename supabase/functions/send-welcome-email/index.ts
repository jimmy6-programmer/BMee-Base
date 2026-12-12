import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { SmtpClient } from "https://deno.land/x/smtp@v0.7.0/mod.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL");
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const SMTP_HOST = Deno.env.get("SMTP_HOST");
const SMTP_PORT_RAW = Deno.env.get("SMTP_PORT");
const SMTP_PORT = (() => {
  const n = Number(SMTP_PORT_RAW || 465);
  if (!Number.isInteger(n) || n < 1 || n > 65535) return 465;
  return n;
})();
const SMTP_USER = Deno.env.get("SMTP_USER");
const SMTP_PASS = Deno.env.get("SMTP_PASS");
const WELCOME_CRON_SECRET = Deno.env.get("WELCOME_CRON_SECRET");

if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY || !SMTP_HOST || !SMTP_USER || !SMTP_PASS || !WELCOME_CRON_SECRET) {
  throw new Error("Missing required environment variables");
}

const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

serve(async (req) => {
  const auth = req.headers.get("Authorization");
  if (auth !== `Bearer ${WELCOME_CRON_SECRET}`) {
    return new Response(JSON.stringify({ error: "unauthorized" }), { status: 401 });
  }

  const { data: rows, error } = await supabase.rpc("claim_welcome_emails", { batch_size: 10 });
  if (error) {
    return new Response(JSON.stringify({ error: "claim_failed" }), { status: 500 });
  }

  let dbUpdateFailed = false;

  for (const row of rows || []) {
    let client: SmtpClient | null = null;
    try {
      client = new SmtpClient();
      await client.connectTLS({
        hostname: SMTP_HOST,
        port: SMTP_PORT,
        username: SMTP_USER,
        password: SMTP_PASS,
      });
      await client.send({
        from: "BMee <bmee.notifications@gmail.com>",
        to: row.email,
        subject: "Your BMee account was successfully created!",
        content: "Hello,\n\nWelcome to BMee!\n\nWe're happy to let you know that your BMee account has been successfully created.\n\nYou can now explore beauty services, discover professionals, book appointments, and shop for beauty products.\n\nThank you for joining BMee!\n\nThe BMee Team",
        html: "<p>Hello,</p><p>Welcome to BMee!</p><p>We're happy to let you know that your BMee account has been successfully created.</p><p>You can now explore beauty services, discover professionals, book appointments, and shop for beauty products.</p><p>Thank you for joining BMee!</p><p>The BMee Team</p>",
      });
      const { error: updateError } = await supabase.from("welcome_email_queue").update({ status: "sent", processed_at: new Date().toISOString() }).eq("id", row.id);
      if (updateError) {
        dbUpdateFailed = true;
      }
    } catch (e) {
      const attempts = row.attempts || 0;
      const nextStatus = attempts >= 5 ? "permanent_failed" : "failed";
      const backoffMinutes = Math.min(60, 2 ** attempts);
      const nextRetry = new Date(Date.now() + backoffMinutes * 60 * 1000).toISOString();
      const sanitized = String(e).slice(0, 500);
      const { error: updateError } = await supabase.from("welcome_email_queue").update({
        status: nextStatus,
        last_error: sanitized,
        next_retry_at: nextStatus === "failed" ? nextRetry : null,
      }).eq("id", row.id);
      if (updateError) {
        dbUpdateFailed = true;
      }
    } finally {
      try { await client?.close(); } catch (_) {}
    }
  }

  if (dbUpdateFailed) {
    return new Response(JSON.stringify({ error: "db_update_failed" }), { status: 500 });
  }
  return new Response(JSON.stringify({ ok: true }), { headers: { "Content-Type": "application/json" } });
});
