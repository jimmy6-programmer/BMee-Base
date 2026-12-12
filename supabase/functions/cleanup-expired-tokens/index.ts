import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(supabaseUrl, serviceKey);

    // Verify cron secret
    const authHeader = req.headers.get("Authorization");
    const cronSecret = Deno.env.get("CRON_SECRET");
    
    if (!cronSecret || authHeader !== `Bearer ${cronSecret}`) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const ninetyDaysAgo = new Date();
    ninetyDaysAgo.setDate(ninetyDaysAgo.getDate() - 90);

    const thirtyDaysAgo = new Date();
    thirtyDaysAgo.setDate(thirtyDaysAgo.getDate() - 30);

    // Find stale devices: active, not revoked, last_used > 90 days ago, 
    // and no successful delivery in last 30 days
    const { data: staleDevices, error: fetchError } = await supabase
      .from("user_devices")
      .select(`
        id,
        fcm_token,
        last_used_at,
        notification_deliveries!inner(status, delivered_at)
      `)
      .eq("is_active", true)
      .is("revoked_at", null)
      .lt("last_used_at", ninetyDaysAgo.toISOString())
      .limit(500);

    if (fetchError) {
      throw fetchError;
    }

    if (!staleDevices || staleDevices.length === 0) {
      return new Response(
        JSON.stringify({ success: true, message: "No expired tokens to clean up", cleaned: 0 }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        }
      );
    }

    let cleanedCount = 0;

    for (const device of staleDevices) {
      const deliveries = (device.notification_deliveries as any[]) || [];
      
      // Check if any delivery was successful in the last 30 days
      const hasRecentSuccess = deliveries.some(
        (d) => d.status === "delivered" && 
               new Date(d.delivered_at) > thirtyDaysAgo
      );

      if (!hasRecentSuccess) {
        // Revoke this device
        const { error: revokeError } = await supabase
          .from("user_devices")
          .update({
            is_active: false,
            revoked_at: new Date().toISOString(),
          })
          .eq("id", device.id);

        if (!revokeError) {
          cleanedCount++;
        }
      }
    }

    return new Response(
      JSON.stringify({ success: true, cleaned: cleanedCount, checked: staleDevices.length }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      }
    );
  } catch (err) {
    console.error("Cleanup expired tokens error:", err);
    return new Response(
      JSON.stringify({ error: err instanceof Error ? err.message : "Internal server error" }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      }
    );
  }
});