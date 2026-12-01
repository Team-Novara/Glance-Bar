// Exercise the production policy with a real NSWindow on the macOS CI desktop.
// The example runs AppKit on the main thread and polls from a worker so native
// changes queued on the main run loop can complete.
#[cfg(target_os = "macos")]
#[allow(dead_code)]
#[path = "../src/window/mod.rs"]
mod window;

#[cfg(target_os = "macos")]
fn check_window(window: &tauri::WebviewWindow) -> Result<(), Box<dyn std::error::Error>> {
    use crate::window::{macos::MacPolicy, PlatformWindowPolicy};
    use std::time::{Duration, Instant};

    if window.is_always_on_top()? {
        return Err("expected the new window to start at its ordinary level".into());
    }
    for floating in [true, false] {
        MacPolicy::set_z_order(window, floating)?;
        let deadline = Instant::now() + Duration::from_secs(5);
        while window.is_always_on_top()? != floating {
            if Instant::now() >= deadline {
                return Err(format!("native window did not apply always-on-top={floating}").into());
            }
            std::thread::sleep(Duration::from_millis(25));
        }
        println!("Observed native always-on-top={floating} on the same macOS window");
    }
    Ok(())
}

#[cfg(target_os = "macos")]
fn main() {
    let mut context = tauri::generate_context!();
    context.config_mut().app.windows.clear();

    let app = tauri::Builder::default()
        .setup(|app| {
            let window = tauri::WebviewWindowBuilder::new(
                app,
                "window-level-check",
                tauri::WebviewUrl::External("about:blank".parse()?),
            )
            .title("Glance Bar window level check")
            .always_on_top(false)
            .build()?;
            let handle = app.handle().clone();
            std::thread::spawn(move || {
                if let Err(error) = check_window(&window) {
                    eprintln!("{error}");
                    handle.exit(1);
                } else {
                    handle.exit(0);
                }
            });
            Ok(())
        })
        .build(context)
        .expect("could not start the macOS window-level check");
    std::process::exit(app.run_return(|_, _| {}));
}

#[cfg(not(target_os = "macos"))]
fn main() {
    eprintln!("The window-level check requires a macOS desktop.");
    std::process::exit(1);
}
