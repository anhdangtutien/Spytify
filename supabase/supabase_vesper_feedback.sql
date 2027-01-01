-- ============================================================================
-- VESPER: ĐOẠN CHAT NGƯỜI DÙNG ĐỒNG Ý CHIA SẺ KHI BẤM 👍 👎
-- ============================================================================
-- Chạy trong Supabase SQL Editor trước khi deploy bản API có `feedback`. Chạy lại được.
-- Không có cột tài khoản: đoạn chat đã bỏ tên và thông tin liên hệ trước khi tới đây.
-- API tự xóa đoạn cũ hơn 180 ngày mỗi khi có đoạn mới.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.spytify_vesper_feedback (
    id UUID PRIMARY KEY,
    good BOOLEAN NOT NULL,
    messages JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS spytify_vesper_feedback_created_at
    ON public.spytify_vesper_feedback (created_at);

-- Chỉ máy chủ đọc và ghi được.
ALTER TABLE public.spytify_vesper_feedback ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.spytify_vesper_feedback FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.spytify_vesper_feedback TO service_role;

NOTIFY pgrst, 'reload schema';

-- Xem các câu bị chê gần đây để sửa lời dẫn và bảng liên tưởng:
--   SELECT created_at, messages FROM public.spytify_vesper_feedback
--   WHERE NOT good ORDER BY created_at DESC LIMIT 50;
