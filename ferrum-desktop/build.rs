fn main() {
    #[cfg(target_os = "windows")]
    {
        println!("cargo:rerun-if-changed=../src-tauri/icons/icon.ico");
        let mut res = winresource::WindowsResource::new();
        res.set_icon("../src-tauri/icons/icon.ico");
        res.set("ProductName", "Spytify");
        res.set("FileDescription", "Spytify");
        res.set("InternalName", "Spytify");
        res.set("OriginalFilename", "Spytify.exe");
        res.set("CompanyName", "Spytify");
        if let Err(err) = res.compile() {
            println!("cargo:warning=winresource skipped: {err}");
        }
    }
}
