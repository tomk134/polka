//! Which of Windows' sound outputs is a PlayStation controller: by the USB device behind it, as names differ by language and an Xbox pad's headset is
//! a "Wireless Controller" as well. And which controller's: by the [`Container`] that all of one controller's devices are in.
//!
//! The game's own sound keeps off such an output (`endpoint.rs`), and the part of this program that reads the pads plays on it. That part also tells
//! here whether headphones are in a pad ([`jack`]), for then the player may want the game there.
use std::sync::Mutex;
use std::time::{Duration, Instant};

use windows::Win32::Foundation::PROPERTYKEY;
use windows::Win32::Media::Audio::{IDeviceTopology, IMMDevice};
use windows::Win32::System::Com::StructuredStorage::PropVariantClear;
use windows::Win32::System::Com::{CLSCTX_ALL, CoTaskMemFree, STGM_READ};
use windows::Win32::System::Variant::VT_CLSID;
use windows::core::GUID;

use crate::lock;

/// Windows' id of one physical device (`DEVPKEY_Device_ContainerId`): a pad on
/// a cable is a HID device and a sound output of the same one. Two pads of one
/// model differ in it, so an output Windows still lists for a pad that is gone
/// is not taken for that of the pad there now.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Container(u128);

impl Container {
    /// `None` for the ids that tell no device from another: null, and the one
    /// of everything that is part of the PC itself
    /// (`{00000000-0000-0000-FFFF-FFFFFFFFFFFF}`).
    pub fn new(id: u128) -> Option<Container> {
        const THE_PC: u128 = 0xffff_ffff_ffff_ffff;
        (id != 0 && id != THE_PC).then_some(Container(id))
    }
}

/// DualSense, DualSense Edge, DualShock 4 (two) and Sony's wireless adapter.
/// Not the vendor alone: Sony's headsets share it.
const PADS: [&str; 5] = ["pid_0ce6", "pid_0df2", "pid_05c4", "pid_09cc", "pid_0ba0"];

/// Whether a device path is one of [`PADS`].
fn is_pad_path(path: &str) -> bool {
    let path = path.to_ascii_lowercase();
    path.contains("vid_054c") && PADS.iter().any(|pid| path.contains(pid))
}

/// Where Windows or Wine does not say what device is behind the output.
fn is_pad_name(name: &str) -> bool {
    name.contains("DualSense") || name.contains("Wireless Controller") && !name.contains("Xbox")
}

fn is_pad(path: Option<&str>, name: &str) -> bool {
    match path {
        // A path without a USB id (Bluetooth's, a virtual one) says nothing.
        Some(path) if path.to_ascii_lowercase().contains("vid_") => is_pad_path(path),
        _ => is_pad_name(name),
    }
}

/// The two with actuators and a speaker on their sound output.
const DUALSENSES: [&str; 2] = ["pid_0ce6", "pid_0df2"];

/// Whether the output is a DualSense's or a DualSense Edge's. Narrower than
/// [`is_pad`], which is what the game's own sound keeps off.
fn is_dualsense(path: Option<&str>, name: &str) -> bool {
    match path.map(str::to_ascii_lowercase) {
        Some(path) if path.contains("vid_") => path.contains("vid_054c") && DUALSENSES.iter().any(|pid| path.contains(pid)),
        _ => is_pad_name(name),
    }
}

/// Whether the output `device`, called `name`, is a PlayStation controller's.
///
/// # Safety
/// COM is up on this thread.
pub unsafe fn is_controller(device: &IMMDevice, name: &str) -> bool {
    // SAFETY: the caller's.
    is_pad(unsafe { behind(device) }.as_deref(), name)
}

/// [`is_dualsense`] of the output `device`, called `name`.
///
/// # Safety
/// As [`is_controller`].
pub unsafe fn dualsense(device: &IMMDevice, name: &str) -> bool {
    // SAFETY: the caller's.
    is_dualsense(unsafe { behind(device) }.as_deref(), name)
}

/// The physical device that the output `device` is a part of, where Windows
/// says.
///
/// # Safety
/// As [`is_controller`].
pub unsafe fn container(device: &IMMDevice) -> Option<Container> {
    /// `PKEY_Device_ContainerId`.
    const CONTAINER_ID: PROPERTYKEY =
        PROPERTYKEY { fmtid: GUID::from_u128(0x8c7ed206_3f8a_4827_b3ab_ae9e1faefc6c), pid: 2 };
    // SAFETY: COM calls on the endpoint; the property is read as the type it
    // says it is, then freed.
    let id = unsafe {
        let mut value = device.OpenPropertyStore(STGM_READ).ok()?.GetValue(&CONTAINER_ID).ok()?;
        let inner = &value.Anonymous.Anonymous;
        let id = (inner.vt == VT_CLSID && !inner.Anonymous.puuid.is_null()).then(|| (*inner.Anonymous.puuid).to_u128());
        let _ = PropVariantClear(&mut value);
        id
    };
    Container::new(id?)
}

/// The path of the device behind an output, where Windows says.
///
/// # Safety
/// As [`is_controller`].
unsafe fn behind(device: &IMMDevice) -> Option<String> {
    // SAFETY: COM calls on the endpoint; the string is ours to free.
    unsafe {
        device
            .Activate::<IDeviceTopology>(CLSCTX_ALL, None)
            .and_then(|topology| topology.GetConnector(0))
            .and_then(|connector| connector.GetDeviceIdConnectedTo())
            .ok()
            .map(|id| {
                let text = id.to_string().unwrap_or_default();
                CoTaskMemFree(Some(id.0 as *const _));
                text
            })
    }
}

/// The pads that said whether headphones are in them.
static JACKS: Mutex<Vec<(Container, bool)>> = Mutex::new(Vec::new());

/// The pad says whether headphones are in it; `None`: it is gone.
pub fn jack(pad: Container, headphones: Option<bool>) {
    let mut jacks = lock(&JACKS);
    jacks.retain(|(of, _)| *of != pad);
    jacks.extend(headphones.map(|there| (pad, there)));
}

/// Whether headphones are in the pad `of`. Its first report comes a little after its sound output, so this waits for it, at most `most`: not for a
/// thread that must not.
pub(crate) fn headphones_within(of: Container, most: Duration) -> Option<bool> {
    let began = Instant::now();
    loop {
        let said = lock(&JACKS).iter().find(|(pad, _)| *pad == of).map(|&(_, there)| there);
        if said.is_some() || began.elapsed() >= most {
            return said;
        }
        std::thread::sleep(Duration::from_millis(5));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_pad_says_whether_headphones_are_in_it_until_it_is_gone() {
        let (one, other) = (Container(1), Container(2));
        let now = |pad| headphones_within(pad, Duration::ZERO);
        jack(one, Some(false));
        jack(other, Some(true));
        assert_eq!((now(one), now(other), now(Container(3))), (Some(false), Some(true), None));
        jack(one, Some(true));
        jack(other, None);
        assert_eq!((now(one), now(other)), (Some(true), None));
        jack(one, None);
        assert_eq!(headphones_within(one, Duration::from_millis(10)), None);
    }

    #[test]
    fn a_controllers_output_is_told_by_its_usb_id() {
        let path = |ids: &str| format!(r"{{2}}.\\?\usb#{ids}&mi_00#7&1&0&0000#{{6994ad04-93ef-11d0-a3cc-00a0c9223196}}\global/00010001");
        for (ids, name, wanted) in [
            ("VID_054C&PID_0CE6", "Speakers (DualSense Wireless Controller)", true),
            ("vid_054c&pid_0df2", "Lautsprecher (DualSense Edge Wireless Controller)", true),
            ("vid_054c&pid_0ce6", "a name of the player's own", true),
            ("vid_054c&pid_05c4", "Speakers (Wireless Controller)", true),
            ("vid_054c&pid_09cc", "Speakers (Wireless Controller)", true),
            ("vid_054c&pid_0ba0", "Speakers (Wireless Controller)", true),
            // A Sony headset, an Xbox pad's, a sound card.
            ("vid_054c&pid_0d58", "Speakers (WH-1000XM4)", false),
            ("vid_045e&pid_0b12", "Headset (Xbox Wireless Controller)", false),
            ("vid_1532&pid_0ce6", "Speakers (Wireless Controller)", false),
        ] {
            assert_eq!(is_pad(Some(&path(ids)), name), wanted, "{ids} {name}");
        }
    }

    /// The actuators and the speaker are a DualSense's and an Edge's alone.
    #[test]
    fn only_a_dualsense_or_an_edge_is_played_on() {
        let of = |ids: &str| is_dualsense(Some(&format!(r"{{2}}.\\?\usb#{ids}&mi_00#7&1&0&0000")), "Speakers (Wireless Controller)");
        assert!(of("VID_054C&PID_0CE6"));
        assert!(of("vid_054c&pid_0df2"));
        for other in ["vid_054c&pid_05c4", "vid_054c&pid_09cc", "vid_054c&pid_0ba0", "vid_054c&pid_0d58", "vid_1532&pid_0ce6"] {
            assert!(!of(other), "{other}");
        }
        assert!(is_dualsense(None, "Speakers (DualSense Wireless Controller)"));
        assert!(!is_dualsense(None, "Speakers (Realtek(R) Audio)"));
    }

    #[test]
    fn an_id_that_tells_no_device_from_another_is_none() {
        assert_eq!(Container::new(0), None);
        assert_eq!(Container::new(0x00000000_0000_0000_ffff_ffffffffffff), None);
        let pad = 0xec923e11_a71a_11f1_8593_00155d520868;
        assert_eq!(Container::new(pad), Some(Container(pad)));
        assert_ne!(Container::new(pad), Container::new(pad + 1));
    }

    #[test]
    fn and_by_its_name_only_where_no_id_is_told() {
        for path in [None, Some(""), Some(r"\\?\hdaudio#func_01")] {
            assert!(is_pad(path, "Speakers (DualSense Wireless Controller)"));
            assert!(is_pad(path, "Speakers (Wireless Controller)"));
            assert!(!is_pad(path, "Headset (Xbox Wireless Controller)"));
            assert!(!is_pad(path, "Speakers (Realtek(R) Audio)"));
        }
    }
}
