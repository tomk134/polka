//! One saver of settings.ini at a time, the menu or the launcher. Each reads
//! the file, changes one setting and puts the file back; between the last
//! look and the putting back the other must not save.
//!
//! The launcher has the other side (`launcher/src-tauri/src/settings/turn.rs`).

/// Held for the length of a save.
pub(crate) struct Turn(#[cfg(windows)] windows_sys::Win32::Foundation::HANDLE);

/// Not worth a stuck menu: a saver that holds it longer hangs, and the look
/// at the file before it is replaced still stands.
#[cfg(windows)]
const LONGEST_MS: u32 = 500;

#[cfg(windows)]
pub(crate) fn turn() -> Option<Turn> {
    use windows_sys::Win32::Foundation::{CloseHandle, WAIT_ABANDONED, WAIT_OBJECT_0};
    use windows_sys::Win32::System::Threading::{CreateMutexW, WaitForSingleObject};
    let name: Vec<u16> = "Local\\VODKA-settings-ini\0".encode_utf16().collect();
    // SAFETY: a terminated name, and a handle this function owns until the
    // returned value's drop, on the same thread, gives it back.
    unsafe {
        let mutex = CreateMutexW(std::ptr::null(), 0, name.as_ptr());
        if mutex.is_null() {
            return None;
        }
        // Abandoned: the other closed as it saved. Files are replaced whole.
        if matches!(WaitForSingleObject(mutex, LONGEST_MS), WAIT_OBJECT_0 | WAIT_ABANDONED) {
            return Some(Turn(mutex));
        }
        CloseHandle(mutex);
        None
    }
}

#[cfg(not(windows))]
pub(crate) fn turn() -> Option<Turn> {
    None
}

#[cfg(windows)]
impl Drop for Turn {
    fn drop(&mut self) {
        // SAFETY: `turn` took the mutex on this thread; raw handles keep the
        // value from being sent to another.
        unsafe {
            windows_sys::Win32::System::Threading::ReleaseMutex(self.0);
            windows_sys::Win32::Foundation::CloseHandle(self.0);
        }
    }
}
