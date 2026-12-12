import { describe, it } from "node:test";
import { strict as assert } from "node:assert";

// Booking transition validation rules mirroring update_booking_status() RPC
function validateBookingTransition(
  currentStatus: string,
  newStatus: string,
): { allowed: boolean; error?: string } {
  // Never allow manually setting paid
  if (newStatus === "paid") {
    return {
      allowed: false,
      error: "Cannot manually set booking status to paid",
    };
  }

  // No-op if status unchanged
  if (currentStatus === newStatus) {
    return { allowed: true };
  }

  if (newStatus === "cancelled") {
    if (!["pending", "paid", "confirmed"].includes(currentStatus)) {
      return {
        allowed: false,
        error: `Cannot cancel booking from status ${currentStatus}`,
      };
    }
    return { allowed: true };
  }

  if (newStatus === "confirmed") {
    if (!["pending", "paid"].includes(currentStatus)) {
      return {
        allowed: false,
        error: `Cannot confirm booking from status ${currentStatus}`,
      };
    }
    return { allowed: true };
  }

  if (newStatus === "in_progress") {
    if (currentStatus !== "confirmed") {
      return {
        allowed: false,
        error: `Cannot set booking to in_progress from status ${currentStatus}`,
      };
    }
    return { allowed: true };
  }

  if (newStatus === "completed") {
    if (currentStatus !== "in_progress") {
      return {
        allowed: false,
        error: `Cannot complete booking from status ${currentStatus}`,
      };
    }
    return { allowed: true };
  }

  return { allowed: false, error: `Invalid target status ${newStatus}` };
}

describe("booking transitions", () => {
  it("pending → confirmed is allowed", () => {
    const result = validateBookingTransition("pending", "confirmed");
    assert(result.allowed);
  });

  it("paid → confirmed is allowed", () => {
    const result = validateBookingTransition("paid", "confirmed");
    assert(result.allowed);
  });

  it("confirmed → in_progress is allowed", () => {
    const result = validateBookingTransition("confirmed", "in_progress");
    assert(result.allowed);
  });

  it("in_progress → completed is allowed", () => {
    const result = validateBookingTransition("in_progress", "completed");
    assert(result.allowed);
  });

  it("cancellation from pending is allowed", () => {
    const result = validateBookingTransition("pending", "cancelled");
    assert(result.allowed);
  });

  it("cancellation from paid is allowed", () => {
    const result = validateBookingTransition("paid", "cancelled");
    assert(result.allowed);
  });

  it("cancellation from confirmed is allowed", () => {
    const result = validateBookingTransition("confirmed", "cancelled");
    assert(result.allowed);
  });

  it("cannot manually set paid", () => {
    const result = validateBookingTransition("pending", "paid");
    assert(!result.allowed);
    assert(result.error?.includes("paid"));
  });

  it("cannot confirm from in_progress", () => {
    const result = validateBookingTransition("in_progress", "confirmed");
    assert(!result.allowed);
  });

  it("cannot complete from confirmed", () => {
    const result = validateBookingTransition("confirmed", "completed");
    assert(!result.allowed);
  });

  it("cannot cancel from completed", () => {
    const result = validateBookingTransition("completed", "cancelled");
    assert(!result.allowed);
  });

  it("cannot set in_progress from pending", () => {
    const result = validateBookingTransition("pending", "in_progress");
    assert(!result.allowed);
  });

  it("no-op when status unchanged", () => {
    const result = validateBookingTransition("pending", "pending");
    assert(result.allowed);
  });
});
