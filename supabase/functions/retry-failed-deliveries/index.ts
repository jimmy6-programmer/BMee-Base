import { createClient } from "npm:@supabase/supabase-js@2";
import { GoogleAuth } from "npm:google-auth-library@9";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-worker-id",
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

    // This function should be called by a cron job with CRON_SECRET
    const authHeader = req.headers.get("Authorization");
    const cronSecret = Deno.env.get("CRON_SECRET");
    
    if (!cronSecret || authHeader !== `Bearer ${cronSecret}`) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const workerId = `retry-worker-${Date.now()}`;

    // Get FCM credentials
    const fcmProjectId = Deno.env.get("FCM_PROJECT_ID");
    const fcmClientEmail = Deno.env.get("FCM_CLIENT_EMAIL");
    const fcmPrivateKey = Deno.env.get("FCM_PRIVATE_KEY");

    if (!fcmProjectId || !fcmClientEmail || !fcmPrivateKey) {
      console.error("FCM credentials not configured");
      return new Response(JSON.stringify({ error: "FCM not configured" }), {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const auth = new GoogleAuth({
      credentials: {
        client_email: fcmClientEmail,
        private_key: fcmPrivateKey.replace(/\\n/g, "\n"),
      },
      scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
    });

    const accessToken = await auth.getAccessToken();
    const fcmUrl = `https://fcm.googleapis.com/v1/projects/${fcmProjectId}/messages:send`;

    // Claim pending/failed deliveries ready for retry
    const { data: claimedDeliveries, error: claimError } = await supabase.rpc(
      "claim_notification_deliveries",
      {
        p_worker_id: workerId,
        p_limit: 100,
        p_stale_claim_interval: "5 minutes",
      }
    );

    if (claimError) {
      throw claimError;
    }

    const deliveries = claimedDeliveries || [];

    if (deliveries.length === 0) {
      return new Response(
        JSON.stringify({ success: true, message: "No deliveries to retry", retried: 0 }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        }
      );
    }

    // Fetch notification details for claimed deliveries
    const notificationIds = [...new Set(deliveries.map((d: any) => d.notification_id))];
    const { data: notifications, error: notifError } = await supabase
      .from("notifications")
      .select("id, title, message, type")
      .in("id", notificationIds);

    if (notifError) {
      throw notifError;
    }

    const notificationMap = new Map(notifications?.map((n) => [n.id, n]) || []);

    // Fetch device tokens for deliveries that have device_id
    const deviceIds = [...new Set(deliveries.map((d: any) => d.device_id).filter(Boolean))];
    const deviceTokenMap = new Map<string, string>();

    if (deviceIds.length > 0) {
      const { data: devices, error: deviceError } = await supabase
        .from("user_devices")
        .select("id, fcm_token")
        .in("id", deviceIds)
        .eq("is_active", true)
        .is("revoked_at", null);

      if (deviceError) {
        throw deviceError;
      }

      devices?.forEach((d) => deviceTokenMap.set(d.id, d.fcm_token));
    }

    let retriedCount = 0;
    let failedCount = 0;
    let revokedCount = 0;

    // Process each claimed delivery
    for (const delivery of deliveries) {
      const notification = notificationMap.get(delivery.notification_id);
      if (!notification) {
        // Notification deleted, mark delivery as cancelled
        await supabase.rpc("mark_delivery_failed", {
          p_delivery_id: delivery.id,
          p_error_code: "NOTIFICATION_NOT_FOUND",
          p_error_message: "Notification was deleted",
          p_worker_id: workerId,
        });
        failedCount++;
        continue;
      }

      const fcmToken = delivery.device_id ? deviceTokenMap.get(delivery.device_id) : null;

      // If no device token, we can't send via FCM
      if (!fcmToken) {
        await supabase.rpc("mark_delivery_failed", {
          p_delivery_id: delivery.id,
          p_error_code: "NO_DEVICE_TOKEN",
          p_error_message: "No active device token for user",
          p_worker_id: workerId,
        });
        failedCount++;
        continue;
      }

      const message = {
        token: fcmToken,
        notification: {
          title: notification.title,
          body: notification.message,
        },
        data: {
          type: notification.type,
          notification_id: delivery.notification_id,
        },
        android: {
          priority: "high",
          notification: {
            channel_id: notification.type === "promotion" ? "promo_channel" : "default_channel",
          },
        },
        apns: {
          headers: {
            "apns-push-type": "alert",
            "apns-priority": "10",
          },
          payload: {
            aps: {
              alert: { title: notification.title, body: notification.message },
              badge: 1,
              sound: "default",
            },
          },
        },
      };

      try {
        const response = await fetch(fcmUrl, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${accessToken}`,
          },
          body: JSON.stringify({ message }),
        });

        const result = await response.json();

        if (response.ok) {
          await supabase.rpc("mark_delivery_sent", {
            p_delivery_id: delivery.id,
            p_fcm_message_id: result.name,
            p_worker_id: workerId,
          });
          retriedCount++;
        } else {
          const errorCode = result.error?.status || "UNKNOWN";
          const errorMessage = result.error?.message || "FCM send failed";

          if (errorCode === "UNREGISTERED" || errorCode === "NOT_FOUND" || errorCode === "INVALID_ARGUMENT") {
            await supabase.rpc("revoke_user_device_by_token", { p_fcm_token: fcmToken });
            await supabase.rpc("mark_delivery_revoked", {
              p_delivery_id: delivery.id,
              p_worker_id: workerId,
            });
            revokedCount++;
          } else {
            await supabase.rpc("mark_delivery_failed", {
              p_delivery_id: delivery.id,
              p_error_code: errorCode,
              p_error_message: errorMessage,
              p_worker_id: workerId,
            });
            failedCount++;
          }
        }
      } catch (err) {
        console.error("FCM retry error:", err);
        await supabase.rpc("mark_delivery_failed", {
          p_delivery_id: delivery.id,
          p_error_code: "NETWORK_ERROR",
          p_error_message: err instanceof Error ? err.message : "Network error",
          p_worker_id: workerId,
        });
        failedCount++;
      }
    }

    return new Response(
      JSON.stringify({ success: true, retried: retriedCount, failed: failedCount, revoked: revokedCount, total: deliveries.length }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      }
    );
  } catch (err) {
    console.error("Retry failed deliveries error:", err);
    return new Response(
      JSON.stringify({ error: err instanceof Error ? err.message : "Internal server error" }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      }
    );
  }
});