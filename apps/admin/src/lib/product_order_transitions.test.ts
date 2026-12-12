import { describe, it } from "node:test";
import { strict as assert } from "node:assert";

// Product order transition validation rules mirroring update_product_order_status() RPC
function validateProductOrderTransition(
  currentStatus: string,
  newStatus: string,
): { allowed: boolean; error?: string } {
  // No-op if status unchanged
  if (currentStatus === newStatus) {
    return { allowed: true };
  }

  if (newStatus === "processing") {
    if (currentStatus !== "paid") {
      return {
        allowed: false,
        error: `Cannot set product order to processing from status ${currentStatus}`,
      };
    }
    return { allowed: true };
  }

  if (newStatus === "shipped") {
    if (currentStatus !== "processing") {
      return {
        allowed: false,
        error: `Cannot ship product order from status ${currentStatus}`,
      };
    }
    return { allowed: true };
  }

  if (newStatus === "delivered") {
    if (currentStatus !== "shipped") {
      return {
        allowed: false,
        error: `Cannot deliver product order from status ${currentStatus}`,
      };
    }
    return { allowed: true };
  }

  if (newStatus === "cancelled") {
    if (!["paid", "processing"].includes(currentStatus)) {
      return {
        allowed: false,
        error: `Cannot cancel product order from status ${currentStatus} (cancellation only before shipment)`,
      };
    }
    return { allowed: true };
  }

  return { allowed: false, error: `Invalid target status ${newStatus}` };
}

describe("product order transitions", () => {
  it("paid → processing is allowed", () => {
    const result = validateProductOrderTransition("paid", "processing");
    assert(result.allowed);
  });

  it("processing → shipped is allowed", () => {
    const result = validateProductOrderTransition("processing", "shipped");
    assert(result.allowed);
  });

  it("shipped → delivered is allowed", () => {
    const result = validateProductOrderTransition("shipped", "delivered");
    assert(result.allowed);
  });

  it("cancellation from paid is allowed", () => {
    const result = validateProductOrderTransition("paid", "cancelled");
    assert(result.allowed);
  });

  it("cancellation from processing is allowed", () => {
    const result = validateProductOrderTransition("processing", "cancelled");
    assert(result.allowed);
  });

  it("cannot cancel from shipped", () => {
    const result = validateProductOrderTransition("shipped", "cancelled");
    assert(!result.allowed);
    assert(result.error?.includes("before shipment"));
  });

  it("cannot process from pending", () => {
    const result = validateProductOrderTransition("pending", "processing");
    assert(!result.allowed);
  });

  it("cannot ship from paid", () => {
    const result = validateProductOrderTransition("paid", "shipped");
    assert(!result.allowed);
  });

  it("cannot deliver from processing", () => {
    const result = validateProductOrderTransition("processing", "delivered");
    assert(!result.allowed);
  });

  it("no refund transition allowed", () => {
    const result = validateProductOrderTransition("delivered", "refunded");
    assert(!result.allowed);
  });

  it("no-op when status unchanged", () => {
    const result = validateProductOrderTransition("paid", "paid");
    assert(result.allowed);
  });
});
