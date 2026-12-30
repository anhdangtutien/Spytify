-- ============================================================================
-- SPYTIFY AI: CHUYỂN HẠN MỨC AI SANG TOKEN/NGÀY (Free 5.000 / Premium 60.000)
-- ============================================================================
-- Chạy trong Supabase SQL Editor trước khi deploy bản API dùng token.
-- Giữ DEFAULT 1 để tương thích ngược nếu còn bản cũ gọi 3 tham số.
-- ============================================================================

DROP FUNCTION IF EXISTS public.spytify_ai_consume(TEXT, DATE, INTEGER);
CREATE OR REPLACE FUNCTION public.spytify_ai_consume(
    p_user_id TEXT,
    p_day DATE,
    p_limit INTEGER,
    p_amount INTEGER DEFAULT 1
)
RETURNS INTEGER LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
    v_used INTEGER;
    v_step INTEGER := GREATEST(COALESCE(p_amount, 1), 1);
BEGIN
    IF p_limit <= 0 THEN
        RETURN -1;
    END IF;
    INSERT INTO public.spytify_ai_usage_daily AS u (user_id, day, used)
    VALUES (p_user_id, p_day, v_step)
    ON CONFLICT (day, user_id) DO UPDATE
        SET used = u.used + v_step
        WHERE u.used < p_limit
    RETURNING u.used INTO v_used;
    RETURN COALESCE(v_used, -1);
END $$;

DROP FUNCTION IF EXISTS public.spytify_ai_refund(TEXT, DATE);
CREATE OR REPLACE FUNCTION public.spytify_ai_refund(
    p_user_id TEXT,
    p_day DATE,
    p_amount INTEGER DEFAULT 1
)
RETURNS VOID LANGUAGE sql SET search_path = '' AS $$
    UPDATE public.spytify_ai_usage_daily
    SET used = GREATEST(used - GREATEST(COALESCE(p_amount, 1), 1), 0)
    WHERE user_id = p_user_id AND day = p_day;
$$;

REVOKE ALL ON FUNCTION public.spytify_ai_consume(TEXT, DATE, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.spytify_ai_consume(TEXT, DATE, INTEGER, INTEGER) TO service_role;
REVOKE ALL ON FUNCTION public.spytify_ai_refund(TEXT, DATE, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.spytify_ai_refund(TEXT, DATE, INTEGER) TO service_role;

-- Cập nhật cấu hình hiện có (nếu đang lưu số lượt nhỏ <= 1000) sang mặc định token.
UPDATE public.spytify_admin_settings
SET value = jsonb_set(
        jsonb_set(value, '{freeDailyAiLimit}', '5000'::jsonb, true),
        '{premiumDailyAiLimit}', '60000'::jsonb, true
    ),
    updated_at = now()
WHERE id = 'ai'
  AND COALESCE((value->>'premiumDailyAiLimit')::int, 0) <= 1000;

-- Mức AI riêng của tài khoản và mã quà tặng tạo khi còn tính theo lượt: 30 lượt thành 60.000 token.
-- Chỉ đổi số từ 1 đến 1000 nên chạy lại không nhân lên lần nữa.
UPDATE public.spytify_profiles
SET ai_daily_limit_override = LEAST(ai_daily_limit_override * 2000, 500000)
WHERE ai_daily_limit_override BETWEEN 1 AND 1000;

UPDATE public.spytify_premium_codes
SET daily_ai_limit = LEAST(daily_ai_limit * 2000, 500000)
WHERE daily_ai_limit BETWEEN 1 AND 1000;

NOTIFY pgrst, 'reload schema';
