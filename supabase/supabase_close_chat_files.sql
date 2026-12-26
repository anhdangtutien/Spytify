-- Đóng kho file chat của app cũ. Không xóa file nào.
-- Quy tắc RESTRICTIVE chặn cả khi còn quy tắc khác cho phép. Mở lại bằng cách xóa quy tắc này.
BEGIN;
DROP POLICY IF EXISTS "Spytify chat files closed" ON storage.objects;
CREATE POLICY "Spytify chat files closed" ON storage.objects
    AS RESTRICTIVE FOR ALL TO public
    USING (bucket_id IS DISTINCT FROM 'spytify-chat-files')
    WITH CHECK (bucket_id IS DISTINCT FROM 'spytify-chat-files');
UPDATE storage.buckets SET public = false WHERE id = 'spytify-chat-files';
COMMIT;

SELECT policyname, permissive FROM pg_policies
WHERE schemaname = 'storage' AND policyname = 'Spytify chat files closed';
