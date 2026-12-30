-- ============================================================================
-- SPYTIFY ADMIN: PHÂN QUYỀN, YÊU CẦU CHỜ DUYỆT & THIẾT BỊ ĐĂNG NHẬP
-- ============================================================================
-- Chạy trong Supabase SQL Editor SAU supabase_premium_and_admin.sql và TRƯỚC KHI
-- deploy bản API có phân quyền. Chạy lại nhiều lần không lỗi và không trả lại
-- quyền đã thu hồi.
--
-- Hai tài khoản gốc (anhdangtutien, spytifycorp) không nằm ở đây. Chúng đi theo
-- biến SPYTIFY_ADMIN_USER_IDS và SPYTIFY_ADMIN_EMAILS trên Cloudflare, nên không
-- ai gỡ được chúng từ trong app.
-- ============================================================================

-- role: 'admin' ngang quyền tài khoản gốc, 'mod' phải gửi yêu cầu với thao tác nhạy cảm.
-- user_id để trống tới khi chính chủ email xác nhận bằng Google lần đầu.
CREATE TABLE IF NOT EXISTS public.spytify_admin_members (
    email TEXT PRIMARY KEY CHECK (email = lower(email)),
    role TEXT NOT NULL CHECK (role IN ('admin', 'mod')),
    user_id TEXT UNIQUE,
    granted_by TEXT NOT NULL,
    granted_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    revoked_at TIMESTAMP WITH TIME ZONE
);

CREATE TABLE IF NOT EXISTS public.spytify_admin_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    requester_id TEXT NOT NULL,
    requester_username TEXT,
    action TEXT NOT NULL,
    target TEXT,
    payload JSONB NOT NULL,
    -- Dữ liệu đang chạy lúc gửi, để không duyệt nhầm một bản đã lỗi thời.
    base JSONB,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'running', 'approved', 'rejected', 'cancelled', 'failed')),
    reviewer_id TEXT,
    reviewer_username TEXT,
    review_note TEXT,
    result JSONB,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    reviewed_at TIMESTAMP WITH TIME ZONE
);
CREATE INDEX IF NOT EXISTS idx_spytify_admin_requests_status
    ON public.spytify_admin_requests(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_spytify_admin_requests_requester
    ON public.spytify_admin_requests(requester_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.spytify_admin_devices (
    user_id TEXT NOT NULL,
    device_hash TEXT NOT NULL,
    device_name TEXT,
    last_ip TEXT,
    first_seen_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    last_seen_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, device_hash)
);

DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'spytify_admin_members', 'spytify_admin_requests', 'spytify_admin_devices'
    ] LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', tbl);
        EXECUTE format('GRANT ALL ON public.%I TO service_role', tbl);
    END LOOP;
END $$;

-- Tài khoản dự phòng ngang quyền hai tài khoản gốc: cấp từ trong Spytify Admin
-- (tab Thành viên & Duyệt) hoặc chèn thủ công email của bạn vào bảng spytify_admin_members.

NOTIFY pgrst, 'reload schema';
