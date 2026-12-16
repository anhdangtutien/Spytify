# Spytify v1.5.9 — Changelog & Release Notes

Ngày phát hành / Release date: `2026-12-16`

## Tổng quan (Tiếng Việt)

Phiên bản **v1.5.9** khắc phục triệt để lỗi **bắt cập nhật lặp lại liên tục** khi Admin lưu cấu hình Hotfix cùng phiên bản (`isHotfix: true`) trên Spytify Dashboard trong lúc GitHub Release chưa có bản build mới hơn.

### Các thay đổi chính
1. **Xác thực Hotfix cùng phiên bản đối chiếu trực tiếp GitHub Release** ([src/services/updater.ts](file:///e:/Spytify-main/src/services/updater.ts)):
   - `evaluateUpdatePolicy` bắt buộc mọi thông báo Hotfix cùng phiên bản (`cfg.version === CURRENT_VERSION`) phải có asset cài đặt tương ứng trên GitHub Release **thực sự mới hơn** cả thời điểm build của binary hiện tại (`> buildTs + 20 phút`) lẫn thời điểm cài đặt trên máy (`> installedAtTs + 60 giây`).
   - Nếu `ghInfo` chưa có hoặc GitHub vẫn đang giữ bộ cài trong cùng cửa sổ build cũ, ứng dụng tự động lưu `spytify_applied_patch_id` và bỏ qua thông báo thay vì tải lại bộ cài cũ.
2. **Realtime Remote Config không bỏ qua bước kiểm tra GitHub** ([src/App.tsx](file:///e:/Spytify-main/src/App.tsx)):
   - `handleRemoteConfigUpdated` chuyển mọi Hotfix cùng phiên bản qua `performStartupUpdateCheck()` để đối chiếu asset trên GitHub Release trước khi hiển thị hộp thoại cập nhật.
3. **Cập nhật mốc thời gian cài đặt khi bấm Hotfix** ([src/components/UpdateModal.tsx](file:///e:/Spytify-main/src/components/UpdateModal.tsx)):
   - Làm mới `spytify_installed_at_<version>` song song với `spytify_applied_patch_id` ngay khi bắt đầu tải bản sửa lỗi để phiên bản sau khi khởi động lại không tự kích hoạt lại cùng patch cũ.
4. **Regression Tests** ([src/services/updater.test.ts](file:///e:/Spytify-main/src/services/updater.test.ts)):
   - Bổ sung unit test xác nhận Hotfix cùng phiên bản không bao giờ lặp lại khi không có bản rebuild mới trên GitHub hoặc vẫn nằm trong cùng build window (**14/14 passed**).

---

## English Summary

**Spytify v1.5.9** eliminates the infinite same-version hotfix update prompt loop:
- `evaluateUpdatePolicy` now requires a verified newer GitHub Release binary (`publishedAt > buildTs + 20m` and `> installedAtTs + 60s`) before prompting any same-version hotfix, persisting `spytify_applied_patch_id` when GitHub still serves the same build window.
- `handleRemoteConfigUpdated` routes same-version hotfixes through `performStartupUpdateCheck()` so Dashboard updates are always cross-checked against GitHub Releases.
- `UpdateModal` updates `spytify_installed_at_<version>` alongside `spytify_applied_patch_id` when installing a hotfix.
