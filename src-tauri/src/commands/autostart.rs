#[cfg(not(target_os = "linux"))]
#[tauri::command]
pub fn get_autostart_enabled(
    autostart: tauri::State<'_, tauri_plugin_autostart::AutoLaunchManager>,
) -> bool {
    autostart.is_enabled().unwrap_or(false)
}

#[cfg(not(target_os = "linux"))]
#[tauri::command]
pub fn set_autostart_enabled(
    autostart: tauri::State<'_, tauri_plugin_autostart::AutoLaunchManager>,
    enabled: bool,
) -> Result<(), String> {
    if enabled {
        autostart
            .enable()
            .map_err(|e| format!("enable autostart failed: {e}"))?;
    } else {
        autostart
            .disable()
            .map_err(|e| format!("disable autostart failed: {e}"))?;
    }
    Ok(())
}

#[cfg(target_os = "linux")]
#[tauri::command]
pub fn get_autostart_enabled(app: tauri::AppHandle) -> bool {
    linux::entry_path(&app).is_ok_and(|path| linux::is_enabled(&path))
}

#[cfg(target_os = "linux")]
#[tauri::command]
pub fn set_autostart_enabled(app: tauri::AppHandle, enabled: bool) -> Result<(), String> {
    let entry = linux::entry_path(&app)?;
    if enabled {
        use tauri::Manager;
        let executable = match app.env().appimage {
            Some(path) => std::path::PathBuf::from(path),
            None => std::env::current_exe().map_err(|e| e.to_string())?,
        };
        linux::enable(&entry, &executable, &app.package_info().name)
    } else {
        match std::fs::remove_file(&entry) {
            Ok(()) => Ok(()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(format!("remove {}: {e}", entry.display())),
        }
    }
}

#[cfg(target_os = "linux")]
mod linux {
    use gio::glib::{KeyFile, KeyFileFlags};
    use std::path::{Path, PathBuf};
    use tauri::Manager;

    const GROUP: &str = "Desktop Entry";

    pub(super) fn entry_path(app: &tauri::AppHandle) -> Result<PathBuf, String> {
        // Preserve the plugin's filename for users with an existing registration.
        app.path()
            .config_dir()
            .map(|dir| {
                dir.join("autostart")
                    .join(format!("{}.desktop", app.package_info().name))
            })
            .map_err(|e| e.to_string())
    }

    pub(super) fn is_enabled(path: &Path) -> bool {
        let entry = KeyFile::new();
        entry.load_from_file(path, KeyFileFlags::NONE).is_ok()
            && entry
                .string(GROUP, "Type")
                .is_ok_and(|ty| ty == "Application")
            && !entry.boolean(GROUP, "Hidden").unwrap_or(false)
    }

    pub(super) fn enable(path: &Path, executable: &Path, name: &str) -> Result<(), String> {
        let executable = executable
            .to_str()
            .ok_or("Executable path is not valid UTF-8")?;
        // Desktop Entry Exec quoting precedes key-file escaping. A literal percent
        // is doubled so a path cannot be interpreted as a launch field code.
        // GLib checks the executable token before expanding literal %% sequences.
        // Keep that token independent of a percent-bearing AppImage path.
        let mut exec = if executable.contains('%') {
            String::from("/usr/bin/env \"")
        } else {
            String::from("\"")
        };
        for ch in executable.chars() {
            match ch {
                '"' | '\\' | '$' | '`' => exec.push('\\'),
                '%' => exec.push('%'),
                _ => {}
            }
            exec.push(ch);
        }
        exec.push_str("\" --minimized");
        let entry = KeyFile::new();
        entry.set_string(GROUP, "Type", "Application");
        entry.set_string(GROUP, "Name", name);
        entry.set_string(GROUP, "Exec", &exec);
        std::fs::create_dir_all(path.parent().ok_or("Missing autostart directory")?)
            .map_err(|e| format!("create autostart directory: {e}"))?;
        entry
            .save_to_file(path)
            .map_err(|e| format!("write {}: {e}", path.display()))
    }

    #[test]
    fn desktop_launcher_preserves_the_executable_and_login_argument() {
        use gio::prelude::*;
        use std::os::unix::fs::PermissionsExt;

        let dir = gio::glib::mkdtemp(std::env::temp_dir().join("glance-autostart-XXXXXX")).unwrap();
        let executable = dir.join("Glance %f ` $ \\ \".AppImage");
        let entry = dir.join("custom config/autostart/Glance Bar.desktop");
        let recording = dir.join("launched");
        std::fs::write(
            &executable,
            "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"${0%/*}/launched\"\n",
        )
        .unwrap();
        std::fs::set_permissions(&executable, std::fs::Permissions::from_mode(0o700)).unwrap();
        enable(&entry, &executable, "Glance Bar").unwrap();
        assert!(is_enabled(&entry));
        let launcher = gio::DesktopAppInfo::from_filename(&entry).unwrap();
        launcher
            .launch(&[], None::<&gio::AppLaunchContext>)
            .unwrap();
        for _ in 0..100 {
            if std::fs::read_to_string(&recording).is_ok_and(|args| args == "--minimized\n") {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(20));
        }
        assert_eq!(
            std::fs::read_to_string(&recording).unwrap(),
            "--minimized\n"
        );

        // Existing registrations written by the previous plugin keep working;
        // an explicitly hidden registration is disabled under the XDG spec.
        std::fs::write(&entry, "[Desktop Entry]\nType=Application\nName=Glance Bar\nExec=/usr/bin/glance-bar --minimized\n").unwrap();
        assert!(is_enabled(&entry));
        std::fs::write(&entry, "[Desktop Entry]\nType=Application\nHidden=true\n").unwrap();
        assert!(!is_enabled(&entry));
        std::fs::remove_dir_all(dir).unwrap();
    }
}
