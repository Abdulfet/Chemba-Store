-- Migration: Market Isolation View & Atomic Idempotent Tally Engine
CREATE TABLE IF NOT EXISTS public.tally_sessions (
    id UUID PRIMARY KEY,
    warehouse_id UUID NOT NULL,
    conducted_by UUID NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('committed', 'voided')) DEFAULT 'committed',
    total_items_counted INTEGER NOT NULL DEFAULT 0,
    total_variance NUMERIC(14, 3) NOT NULL DEFAULT 0,
    notes TEXT,
    started_at TIMESTAMPTZ NOT NULL,
    committed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.tally_session_items (
    id BIGSERIAL PRIMARY KEY,
    session_id UUID NOT NULL REFERENCES public.tally_sessions(id) ON DELETE CASCADE,
    item_id UUID NOT NULL,
    system_qty_snapshot NUMERIC(14, 3) NOT NULL,
    counted_qty NUMERIC(14, 3) NOT NULL CHECK (counted_qty >= 0),
    variance NUMERIC(14, 3) GENERATED ALWAYS AS (counted_qty - system_qty_snapshot) STORED,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (session_id, item_id)
);

CREATE INDEX IF NOT EXISTS idx_tally_sessions_warehouse_date
    ON public.tally_sessions (warehouse_id, committed_at DESC);

ALTER TABLE public.tally_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tally_session_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "tally_sessions_read_authorized" ON public.tally_sessions;
CREATE POLICY "tally_sessions_read_authorized"
    ON public.tally_sessions FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.staff_profiles sp
            WHERE sp.user_id = auth.uid()
              AND sp.is_active = TRUE
              AND sp.role IN ('owner', 'admin', 'storekeeper')
        )
    );

DROP POLICY IF EXISTS "tally_items_read_authorized" ON public.tally_session_items;
CREATE POLICY "tally_items_read_authorized"
    ON public.tally_session_items FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.staff_profiles sp
            WHERE sp.user_id = auth.uid()
              AND sp.is_active = TRUE
              AND sp.role IN ('owner', 'admin', 'storekeeper')
        )
    );

CREATE OR REPLACE FUNCTION public.rpc_commit_tally_session(
    p_session_id UUID,
    p_warehouse_id UUID,
    p_started_at TIMESTAMPTZ,
    p_items JSONB,
    p_notes TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_user_id UUID := auth.uid();
    v_can_tally BOOLEAN;
    v_item JSONB;
    v_item_id UUID;
    v_counted NUMERIC(14, 3);
    v_current_sys NUMERIC(14, 3);
    v_total_var NUMERIC(14, 3) := 0;
    v_count INTEGER := 0;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'UNAUTHORIZED: Authentication required';
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM public.staff_profiles
        WHERE user_id = v_user_id
          AND is_active = TRUE
          AND role IN ('owner', 'admin', 'storekeeper')
    ) INTO v_can_tally;

    IF NOT v_can_tally THEN
        RAISE EXCEPTION 'FORBIDDEN: User lacks inventory tally permission';
    END IF;

    IF EXISTS (SELECT 1 FROM public.tally_sessions WHERE id = p_session_id) THEN
        RETURN jsonb_build_object('status', 'already_committed', 'session_id', p_session_id);
    END IF;

    IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'INVALID_PAYLOAD: At least one counted item is required';
    END IF;

    INSERT INTO public.tally_sessions (id, warehouse_id, conducted_by, started_at, notes)
    VALUES (p_session_id, p_warehouse_id, v_user_id, COALESCE(p_started_at, NOW()), p_notes);

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        v_item_id := (v_item->>'item_id')::UUID;
        v_counted := (v_item->>'counted_qty')::NUMERIC(14, 3);

        IF v_counted < 0 THEN
            RAISE EXCEPTION 'INVALID_QTY: Counted quantity cannot be negative for item %', v_item_id;
        END IF;

        SELECT COALESCE(quantity, 0) INTO v_current_sys
        FROM public.stock_balances
        WHERE warehouse_id = p_warehouse_id AND item_id = v_item_id
        FOR UPDATE;

        v_current_sys := COALESCE(v_current_sys, 0);

        INSERT INTO public.tally_session_items (session_id, item_id, system_qty_snapshot, counted_qty)
        VALUES (p_session_id, v_item_id, v_current_sys, v_counted);

        INSERT INTO public.stock_balances (warehouse_id, item_id, quantity, updated_at)
        VALUES (p_warehouse_id, v_item_id, v_counted, NOW())
        ON CONFLICT (warehouse_id, item_id)
        DO UPDATE SET quantity = EXCLUDED.quantity, updated_at = NOW();

        v_total_var := v_total_var + (v_counted - v_current_sys);
        v_count := v_count + 1;
    END LOOP;

    UPDATE public.tally_sessions
    SET total_items_counted = v_count,
        total_variance = v_total_var
    WHERE id = p_session_id;

    RETURN jsonb_build_object(
        'status', 'committed',
        'session_id', p_session_id,
        'items_counted', v_count,
        'total_variance', v_total_var
    );
END;
$$;

CREATE OR REPLACE VIEW public.v_market_listings
WITH (security_invoker = true) AS
SELECT
    i.id AS item_id,
    i.sku,
    i.name,
    i.category,
    i.unit,
    i.market_price,
    i.thumbnail_url,
    CASE
        WHEN COALESCE(sb.quantity, 0) > i.low_stock_threshold THEN 'in_stock'
        WHEN COALESCE(sb.quantity, 0) > 0 THEN 'limited'
        ELSE 'out_of_stock'
    END AS availability_badge,
    i.updated_at
FROM public.catalog_items i
LEFT JOIN public.stock_balances sb ON sb.item_id = i.id
WHERE i.is_published_to_market = TRUE
  AND i.is_archived = FALSE;

CREATE INDEX IF NOT EXISTS idx_catalog_market_active
    ON public.catalog_items (category, updated_at DESC)
    WHERE is_published_to_market = TRUE AND is_archived = FALSE;
