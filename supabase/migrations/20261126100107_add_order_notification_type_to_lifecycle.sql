BEGIN;

-- Extend the existing notification type allowlist for product-order lifecycle events.
ALTER TABLE public.notifications
  DROP CONSTRAINT notifications_type_check;

ALTER TABLE public.notifications
  ADD CONSTRAINT notifications_type_check
  CHECK (type = ANY (ARRAY['booking','payment','review','promotion','system','order']::text[]));

-- Preserve the existing lifecycle history + event-key idempotency architecture.
-- The only behavior change is the product-order notification type: system -> order.
CREATE OR REPLACE FUNCTION private.capture_bmee_product_order_status_history()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_type text := 'system';
  v_history_id bigint;
  v_reason text := nullif(current_setting('bmee.status_reason', true), '');
  v_title text;
  v_message text;
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF v_actor IS NULL THEN
      v_actor_type := 'system';
    ELSIF EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = v_actor AND u.role = 'admin'
    ) THEN
      v_actor_type := 'admin';
    ELSIF OLD.user_id = v_actor THEN
      v_actor_type := 'customer';
    ELSE
      v_actor_type := 'system';
    END IF;

    INSERT INTO public.product_order_status_history
      (order_id, previous_status, new_status, changed_by, actor_type, reason)
    VALUES
      (NEW.id, OLD.status, NEW.status, v_actor, v_actor_type, v_reason)
    RETURNING id INTO v_history_id;

    v_title := CASE NEW.status
      WHEN 'processing' THEN 'Order processing'
      WHEN 'shipped' THEN 'Order shipped'
      WHEN 'delivered' THEN 'Order delivered'
      WHEN 'cancelled' THEN 'Order cancelled'
      ELSE 'Order updated'
    END;

    v_message := CASE NEW.status
      WHEN 'processing' THEN 'Your order is being processed.'
      WHEN 'shipped' THEN 'Your order has been shipped.'
      WHEN 'delivered' THEN 'Your order has been delivered.'
      WHEN 'cancelled' THEN 'Your order has been cancelled.'
      ELSE 'Your order status has been updated.'
    END;

    PERFORM private.enqueue_bmee_lifecycle_notification(
      'product_order:' || NEW.id::text || ':history:' || v_history_id::text || ':status',
      'product_order',
      NEW.id,
      v_history_id,
      NEW.user_id,
      v_title,
      v_message,
      'order',
      NULL,
      NEW.id,
      jsonb_build_object('entity','product_order','order_id',NEW.id,'status',NEW.status)
    );
  END IF;

  RETURN NEW;
END;
$function$;

COMMIT;
