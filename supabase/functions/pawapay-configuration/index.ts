import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import {
  errorResponse,
  getActiveDepositOptions,
  jsonResponse,
  PAWAPAY_COUNTRIES,
} from "../_shared/pawapay.ts";

serve(async (req: Request) => {
  if (req.method !== "GET") return errorResponse("Method not allowed", 405);
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) {
    return errorResponse("Server configuration error", 500);
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const authResponse = await fetch(`${supabaseUrl}/auth/v1/user`, {
    headers: { Authorization: authHeader, apikey: serviceKey },
  });
  if (!authResponse.ok) return errorResponse("Authentication required", 401);

  try {
    const options = await getActiveDepositOptions();
    const countries = PAWAPAY_COUNTRIES.flatMap((country) => {
      const countryOptions = options.filter((option) => option.country === country.code);
      if (countryOptions.length === 0) return [];
      return [{
        code: country.code,
        name: country.name,
        options: countryOptions,
      }];
    });
    return jsonResponse({ countries });
  } catch (error) {
    console.error("pawapay-configuration: unable to load merchant configuration", error);
    return errorResponse("Payment configuration is temporarily unavailable", 503);
  }
});
