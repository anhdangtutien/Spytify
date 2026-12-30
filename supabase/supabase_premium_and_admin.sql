-- ============================================================================
-- SPYTIFY: GÓI PREMIUM, MÃ QUÀ TẶNG, LƯỢT AI MỖI NGÀY & NHẬT KÝ ADMIN
-- ============================================================================
-- Chạy trong Supabase SQL Editor TRƯỚC KHI deploy bản API có Premium.
-- Chạy lại nhiều lần không lỗi và không đổi dữ liệu đã có.
--
-- Không cột nào ở đây mở cho anon/authenticated. Gói, hạn dùng và lý do khóa chỉ
-- đọc và ghi qua API bằng service_role; app hỏi quyền của chính mình ở /api/account.
-- ============================================================================

-- 1) Cột gói và khóa tài khoản
ALTER TABLE public.spytify_profiles
    ADD COLUMN IF NOT EXISTS plan_tier TEXT NOT NULL DEFAULT 'free',
    ADD COLUMN IF NOT EXISTS premium_expires_at TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS premium_lifetime BOOLEAN NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS premium_granted_at TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS premium_granted_by TEXT,
    ADD COLUMN IF NOT EXISTS premium_source TEXT NOT NULL DEFAULT 'manual',
    ADD COLUMN IF NOT EXISTS premium_note TEXT,
    ADD COLUMN IF NOT EXISTS ai_daily_limit_override INTEGER,
    ADD COLUMN IF NOT EXISTS suspended_until TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS suspended_reason TEXT;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'spytify_profiles_plan_tier_chk') THEN
        ALTER TABLE public.spytify_profiles ADD CONSTRAINT spytify_profiles_plan_tier_chk
            CHECK (plan_tier IN ('free', 'premium'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'spytify_profiles_premium_source_chk') THEN
        ALTER TABLE public.spytify_profiles ADD CONSTRAINT spytify_profiles_premium_source_chk
            CHECK (premium_source IN ('manual', 'giftcode', 'payment', 'tester', 'promo'));
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_spytify_profiles_plan_tier
    ON public.spytify_profiles(plan_tier, premium_expires_at);

-- 2) Mã quà tặng. daily_ai_limit để trống nghĩa là theo mức chung của gói Premium.
CREATE TABLE IF NOT EXISTS public.spytify_premium_codes (
    code TEXT PRIMARY KEY,
    duration_days INTEGER CHECK (duration_days > 0),
    is_lifetime BOOLEAN NOT NULL DEFAULT false,
    daily_ai_limit INTEGER CHECK (daily_ai_limit >= 0),
    max_uses INTEGER NOT NULL DEFAULT 1 CHECK (max_uses > 0),
    used_count INTEGER NOT NULL DEFAULT 0,
    expires_at TIMESTAMP WITH TIME ZONE,
    revoked BOOLEAN NOT NULL DEFAULT false,
    created_by TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    note TEXT,
    CHECK (is_lifetime OR duration_days IS NOT NULL)
);

-- Mỗi tài khoản chỉ đổi một mã một lần, kể cả mã nhiều lượt.
CREATE TABLE IF NOT EXISTS public.spytify_premium_redemptions (
    code TEXT NOT NULL REFERENCES public.spytify_premium_codes(code),
    user_id TEXT NOT NULL,
    redeemed_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    PRIMARY KEY (code, user_id)
);

-- 3) Nhật ký admin
CREATE TABLE IF NOT EXISTS public.spytify_admin_audit_logs (
    id BIGSERIAL PRIMARY KEY,
    admin_id TEXT NOT NULL,
    admin_username TEXT,
    action TEXT NOT NULL,
    target_type TEXT,
    target_id TEXT,
    before_data JSONB,
    after_data JSONB,
    note TEXT,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_spytify_admin_audit_created
    ON public.spytify_admin_audit_logs(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_spytify_admin_audit_target
    ON public.spytify_admin_audit_logs(target_type, target_id);

-- 4) Lượt trò chuyện AI mỗi ngày (ngày theo giờ Việt Nam) và cấu hình chung
CREATE TABLE IF NOT EXISTS public.spytify_ai_usage_daily (
    user_id TEXT NOT NULL,
    day DATE NOT NULL,
    used INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (day, user_id)
);

CREATE TABLE IF NOT EXISTS public.spytify_admin_settings (
    id TEXT PRIMARY KEY,
    value JSONB NOT NULL,
    updated_by TEXT,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'spytify_premium_codes', 'spytify_premium_redemptions', 'spytify_admin_audit_logs',
        'spytify_ai_usage_daily', 'spytify_admin_settings'
    ] LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', tbl);
        EXECUTE format('GRANT ALL ON public.%I TO service_role', tbl);
    END LOOP;
END $$;
REVOKE ALL ON SEQUENCE public.spytify_admin_audit_logs_id_seq FROM anon, authenticated;
GRANT USAGE, SELECT ON SEQUENCE public.spytify_admin_audit_logs_id_seq TO service_role;

-- 5) Trừ một lượt AI. Trả về số lượt đã dùng, hoặc -1 khi đã hết.
CREATE OR REPLACE FUNCTION public.spytify_ai_consume(p_user_id TEXT, p_day DATE, p_limit INTEGER)
RETURNS INTEGER LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
    v_used INTEGER;
BEGIN
    IF p_limit <= 0 THEN
        RETURN -1;
    END IF;
    INSERT INTO public.spytify_ai_usage_daily AS u (user_id, day, used)
    VALUES (p_user_id, p_day, 1)
    ON CONFLICT (day, user_id) DO UPDATE SET used = u.used + 1 WHERE u.used < p_limit
    RETURNING u.used INTO v_used;
    RETURN COALESCE(v_used, -1);
END $$;

-- Trả lại lượt khi AI không trả lời được.
CREATE OR REPLACE FUNCTION public.spytify_ai_refund(p_user_id TEXT, p_day DATE)
RETURNS VOID LANGUAGE sql SET search_path = '' AS $$
    UPDATE public.spytify_ai_usage_daily SET used = GREATEST(used - 1, 0)
    WHERE user_id = p_user_id AND day = p_day;
$$;

CREATE OR REPLACE FUNCTION public.spytify_ai_total(p_day DATE)
RETURNS BIGINT LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT COALESCE(SUM(used), 0) FROM public.spytify_ai_usage_daily WHERE day = p_day;
$$;

-- 6) Đổi mã quà tặng trong một giao dịch: hai người bấm cùng lúc không dùng chung lượt cuối.
CREATE OR REPLACE FUNCTION public.spytify_redeem_premium_code(p_code TEXT, p_user_id TEXT)
RETURNS JSONB LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
    v_code public.spytify_premium_codes%ROWTYPE;
    v_user public.spytify_profiles%ROWTYPE;
    v_active BOOLEAN;
    v_expires TIMESTAMP WITH TIME ZONE;
BEGIN
    SELECT * INTO v_code FROM public.spytify_premium_codes WHERE code = p_code FOR UPDATE;
    IF NOT FOUND OR v_code.revoked THEN
        RETURN jsonb_build_object('ok', false, 'code', 'CODE_INVALID');
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.spytify_premium_redemptions r WHERE r.code = p_code AND r.user_id = p_user_id
    ) THEN
        RETURN jsonb_build_object('ok', false, 'code', 'CODE_ALREADY_USED');
    END IF;
    IF v_code.expires_at IS NOT NULL AND v_code.expires_at <= now() THEN
        RETURN jsonb_build_object('ok', false, 'code', 'CODE_EXPIRED');
    END IF;
    IF v_code.used_count >= v_code.max_uses THEN
        RETURN jsonb_build_object('ok', false, 'code', 'CODE_EXHAUSTED');
    END IF;

    SELECT * INTO v_user FROM public.spytify_profiles WHERE id = p_user_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'code', 'PROFILE_NOT_FOUND');
    END IF;
    IF v_user.plan_tier = 'premium' AND v_user.premium_lifetime THEN
        RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_LIFETIME');
    END IF;

    v_active := v_user.plan_tier = 'premium' AND COALESCE(v_user.premium_expires_at > now(), false);
    IF NOT v_code.is_lifetime THEN
        v_expires := (CASE WHEN v_active THEN v_user.premium_expires_at ELSE now() END)
            + make_interval(days => v_code.duration_days);
    END IF;

    UPDATE public.spytify_profiles SET
        plan_tier = 'premium',
        premium_lifetime = v_code.is_lifetime,
        premium_expires_at = v_expires,
        premium_granted_at = now(),
        premium_granted_by = v_code.created_by,
        premium_source = 'giftcode',
        premium_note = 'Giftcode ' || p_code,
        ai_daily_limit_override = COALESCE(
            v_code.daily_ai_limit, CASE WHEN v_active THEN v_user.ai_daily_limit_override END)
    WHERE id = p_user_id;
    INSERT INTO public.spytify_premium_redemptions (code, user_id) VALUES (p_code, p_user_id);
    UPDATE public.spytify_premium_codes SET used_count = used_count + 1 WHERE code = p_code;
    RETURN jsonb_build_object('ok', true);
END $$;

-- 7) Đăng xuất phiên Google. Phiên này do Supabase Auth giữ nên tăng token_version
-- không chạm tới. Trả về false khi không xóa được.
CREATE OR REPLACE FUNCTION public.spytify_revoke_google_sessions(p_auth_user_id TEXT)
RETURNS BOOLEAN LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    DELETE FROM auth.sessions WHERE user_id::text = p_auth_user_id;
    RETURN true;
EXCEPTION WHEN insufficient_privilege OR undefined_table OR invalid_schema_name THEN
    RETURN false;
END $$;

DO $$
DECLARE
    fn TEXT;
BEGIN
    FOREACH fn IN ARRAY ARRAY[
        'spytify_ai_consume(text, date, integer)', 'spytify_ai_refund(text, date)', 'spytify_ai_total(date)',
        'spytify_redeem_premium_code(text, text)', 'spytify_revoke_google_sessions(text)'
    ] LOOP
        EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', fn);
        EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO service_role', fn);
    END LOOP;
END $$;

-- PostgREST đọc lại cấu trúc bảng ngay, không phải chờ.
NOTIFY pgrst, 'reload schema';
