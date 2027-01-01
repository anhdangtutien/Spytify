-- ============================================================================
-- SPY JAM: GIỚI HẠN SỐ MÁY CHỦ MỖI NGƯỜI TỰ TẠO (Free 2 / Premium 5)
-- ============================================================================
-- Chạy trong Supabase SQL Editor TRƯỚC khi deploy API mới. Chạy lại nhiều lần được.
-- File này chỉ thêm ba hàm, không tạo bảng, không sửa và không xóa máy chủ nào đang có.
-- Đếm và ghi trên sổ đăng ký trong spytify_direct_messages, vì bản thật không có bảng
-- spytify_community_servers. Đừng tạo bảng đó khi chưa chép sổ đăng ký sang: bảng có dòng
-- đầu tiên là app ngừng đọc sổ đăng ký, máy chủ cũ sẽ biến mất khỏi danh sách.
-- Mức 2 và 5 do API truyền vào, đổi được trong Spytify Admin.
-- ============================================================================

-- Sổ đăng ký máy chủ lưu nội dung dạng chữ. Dòng hỏng trả về NULL thay vì làm lỗi cả câu lệnh.
CREATE OR REPLACE FUNCTION public.spytify_parse_json(p_text TEXT)
RETURNS JSONB LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
BEGIN
    RETURN p_text::JSONB;
EXCEPTION WHEN OTHERS THEN
    RETURN NULL;
END $$;

-- Mỗi người đang có mấy máy chủ tự tạo. Không tính máy chủ đã xóa hay bị admin ẩn.
CREATE OR REPLACE FUNCTION public.spytify_server_counts(p_user_ids TEXT[])
RETURNS TABLE (user_id TEXT, owned INTEGER) LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT made.creator, count(*)::INTEGER
    FROM (
        SELECT COALESCE(reg.data->>'created_by', reg.data->>'owner_id', reg.sender_id) AS creator
        FROM (
            SELECT m.sender_id, public.spytify_parse_json(m.content) AS data
            FROM public.spytify_direct_messages m
            WHERE m.room_id = 'spytify_servers_registry'
              AND m.id LIKE 'srv\_reg\_%'
              AND m.id <> 'srv_reg_srv_spytify_official'
        ) reg
        WHERE reg.data->>'deleted' IS DISTINCT FROM 'true'
    ) made
    WHERE made.creator = ANY (p_user_ids)
    GROUP BY made.creator;
$$;

-- p_row là dòng của máy chủ mới trong sổ đăng ký, do API soạn sẵn.
CREATE OR REPLACE FUNCTION public.spytify_create_server(p_user_id TEXT, p_row JSONB, p_limit INTEGER)
RETURNS JSONB LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
    v_owned INTEGER;
BEGIN
    -- Hai yêu cầu tạo của cùng một người phải chờ nhau, nên không cùng lấy chỗ cuối được.
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('spytify_create_server:' || p_user_id, 0));

    v_owned := COALESCE((SELECT c.owned FROM public.spytify_server_counts(ARRAY[p_user_id]) c), 0);
    IF v_owned >= p_limit THEN
        RETURN jsonb_build_object('ok', false, 'code', 'SERVER_LIMIT_REACHED', 'owned', v_owned);
    END IF;

    -- Chỉ ghi đè dòng của máy chủ đã xóa, không đụng máy chủ đang dùng hay bị admin ẩn.
    INSERT INTO public.spytify_direct_messages AS m (
        id, room_id, sender_id, receiver_id, sender_username, sender_display_name, sender_avatar,
        content, created_at, sent_at
    )
    VALUES (
        p_row->>'id', 'spytify_servers_registry', p_user_id, p_row->>'receiver_id', p_row->>'sender_username',
        p_row->>'sender_display_name', p_row->>'sender_avatar', p_row->>'content', p_row->>'created_at', now()
    )
    ON CONFLICT (id) DO UPDATE
        SET sender_id = EXCLUDED.sender_id, sender_username = EXCLUDED.sender_username,
            sender_display_name = EXCLUDED.sender_display_name, sender_avatar = EXCLUDED.sender_avatar,
            content = EXCLUDED.content, created_at = EXCLUDED.created_at, sent_at = EXCLUDED.sent_at
        WHERE m.room_id = 'spytify_servers_registry'
          AND public.spytify_parse_json(m.content)->>'deleted' = 'true'
          AND public.spytify_parse_json(m.content)->>'moderated' IS DISTINCT FROM 'true';
    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'code', 'SERVER_EXISTS', 'owned', v_owned);
    END IF;
    RETURN jsonb_build_object('ok', true, 'owned', v_owned + 1);
END $$;

REVOKE ALL ON FUNCTION public.spytify_parse_json(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.spytify_parse_json(text) TO service_role;
REVOKE ALL ON FUNCTION public.spytify_server_counts(text[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.spytify_server_counts(text[]) TO service_role;
REVOKE ALL ON FUNCTION public.spytify_create_server(text, jsonb, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.spytify_create_server(text, jsonb, integer) TO service_role;

NOTIFY pgrst, 'reload schema';
