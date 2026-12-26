//! Mở trang đăng nhập ngay trong app trên iPhone.
//!
//! Nếu chuyển sang Safari thì iOS cho app ngủ sau vài giây và cổng nội bộ chờ
//! kết quả ngừng trả lời. `ASWebAuthenticationSession` giữ app chạy phía trước,
//! và Google chấp nhận kiểu trang này (Google chặn WebView nhúng).

use crate::i18n::tr;
use block2::RcBlock;
use dispatch2::DispatchQueue;
use objc2::rc::Retained;
use objc2::runtime::ProtocolObject;
use objc2::{define_class, msg_send, AnyThread, MainThreadMarker, MainThreadOnly};
use objc2_authentication_services::{
    ASPresentationAnchor, ASWebAuthenticationPresentationContextProviding,
    ASWebAuthenticationSession, ASWebAuthenticationSessionErrorCode,
};
use objc2_foundation::{NSError, NSObject, NSObjectProtocol, NSString, NSURL};
use objc2_ui_kit::{UIApplication, UIWindow, UIWindowScene};
use std::cell::RefCell;
use std::sync::{Arc, Mutex};

/// Kết quả về qua cổng nội bộ nên mã này không bao giờ được gọi tới. iOS chỉ
/// đòi có một giá trị, không cần khai báo trong Info.plist.
const UNUSED_CALLBACK_SCHEME: &str = "stream.spytify.app.signin";

type CloseReason = Arc<Mutex<Option<String>>>;

struct OpenPage {
    session: Retained<ASWebAuthenticationSession>,
    // Phiên chỉ giữ tham chiếu yếu tới đối tượng này.
    _anchor: Retained<AnchorProvider>,
}

thread_local! {
    /// Chỉ dùng trên luồng chính.
    static OPEN_PAGE: RefCell<Option<OpenPage>> = const { RefCell::new(None) };
}

define_class!(
    // SAFETY: NSObject không đòi gì thêm ở lớp con, và lớp này không có Drop.
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "SpytifySignInAnchorProvider"]
    struct AnchorProvider;

    unsafe impl NSObjectProtocol for AnchorProvider {}

    unsafe impl ASWebAuthenticationPresentationContextProviding for AnchorProvider {
        #[unsafe(method_id(presentationAnchorForWebAuthenticationSession:))]
        fn presentation_anchor(
            &self,
            _session: &ASWebAuthenticationSession,
        ) -> Retained<ASPresentationAnchor> {
            let mtm = self.mtm();
            let window = app_window(mtm).unwrap_or_else(|| UIWindow::new(mtm));
            Retained::into_super(Retained::into_super(Retained::into_super(window)))
        }
    }
);

impl AnchorProvider {
    fn new(mtm: MainThreadMarker) -> Retained<Self> {
        // SAFETY: `init` của NSObject luôn hợp lệ.
        unsafe { msg_send![super(Self::alloc(mtm).set_ivars(())), init] }
    }
}

fn app_window(mtm: MainThreadMarker) -> Option<Retained<UIWindow>> {
    UIApplication::sharedApplication(mtm)
        .connectedScenes()
        .iter()
        .filter_map(|scene| scene.downcast::<UIWindowScene>().ok())
        .find_map(|scene| scene.keyWindow().or_else(|| scene.windows().firstObject()))
}

/// Trang đăng nhập đang mở. Bỏ giá trị này thì trang tự đóng.
pub struct SignInPage {
    closed: CloseReason,
}

impl SignInPage {
    pub fn open(url: &str) -> Self {
        let closed = CloseReason::default();
        let (url, reason) = (url.to_string(), closed.clone());
        DispatchQueue::main().exec_async(move || {
            if let Err(message) = present(&url, reason.clone()) {
                set_reason(&reason, message);
            }
        });
        Self { closed }
    }

    /// Lý do trang đã đóng, hoặc None khi trang còn mở.
    pub fn close_reason(&self) -> Option<String> {
        self.closed.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }
}

impl Drop for SignInPage {
    fn drop(&mut self) {
        DispatchQueue::main().exec_async(|| {
            if let Some(page) = OPEN_PAGE.take() {
                // SAFETY: đang ở luồng chính. Hủy phiên đã đóng thì không có tác dụng.
                unsafe { page.session.cancel() };
            }
        });
    }
}

fn set_reason(reason: &CloseReason, message: String) {
    *reason.lock().unwrap_or_else(|e| e.into_inner()) = Some(message);
}

fn present(url: &str, reason: CloseReason) -> Result<(), String> {
    let failed = || tr("Không mở được trang đăng nhập.", "Couldn't open the sign-in page.").to_string();
    let mtm = MainThreadMarker::new().ok_or_else(failed)?;
    let url = NSURL::URLWithString(&NSString::from_str(url)).ok_or_else(failed)?;

    let on_close = RcBlock::new(move |_url: *mut NSURL, error: *mut NSError| {
        // SAFETY: iOS đưa vào null hoặc một NSError còn sống trong lúc gọi.
        let message = match unsafe { error.as_ref() } {
            Some(e) if e.code() != ASWebAuthenticationSessionErrorCode::CanceledLogin.0 => {
                e.localizedDescription().to_string()
            }
            _ => tr("Bạn đã đóng trang đăng nhập.", "You closed the sign-in page.").to_string(),
        };
        set_reason(&reason, message);
    });
    let anchor = AnchorProvider::new(mtm);
    // `initWithURL:callback:` chỉ có từ iOS 17.4, app hỗ trợ từ iOS 15.
    #[allow(deprecated)]
    // SAFETY: khối lệnh hợp lệ và được phiên giữ lại; mọi lời gọi ở luồng chính.
    let (session, started) = unsafe {
        let session = ASWebAuthenticationSession::initWithURL_callbackURLScheme_completionHandler(
            ASWebAuthenticationSession::alloc(),
            &url,
            Some(&NSString::from_str(UNUSED_CALLBACK_SCHEME)),
            RcBlock::as_ptr(&on_close),
        );
        session.setPresentationContextProvider(Some(ProtocolObject::from_ref(&*anchor)));
        let started = session.start();
        (session, started)
    };
    if !started {
        return Err(failed());
    }
    OPEN_PAGE.set(Some(OpenPage { session, _anchor: anchor }));
    Ok(())
}
