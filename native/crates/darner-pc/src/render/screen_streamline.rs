//! What Streamline is given of a frame at its present, on the window's queue: the picture as the window shows it but without the interface, and the
//! interface with our panels alone. It makes the pictures between of the first and lays the second over each as it is. A part of [`super`].
//!
//! Both are drawn as the window's own picture is, by the same programs, so that nothing jumps between a generated picture and the frame's own: how
//! bright it is, where the radar is and how large, the black beside a menu.
use windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow;

use super::super::generate;
use super::super::streamline::{Formats, Is, Tag};
use super::*;

/// What goes with a frame that Streamline is to make pictures to.
pub(super) struct Between {
    /// So many.
    pub(super) count: u32,
    pub(super) movements: DXGI_FORMAT,
    pub(super) depth: DXGI_FORMAT,
}

/// The two pictures. (One of each: it copies them in the list they are named in.)
pub(super) struct Layers {
    /// Without the interface; the interface alone.
    pub(super) both: [ID3D12Resource; 2],
    pub(super) places: [D3D12_CPU_DESCRIPTOR_HANDLE; 2],
    _views: ID3D12DescriptorHeap,
    size: [u32; 2],
    format: DXGI_FORMAT,
    pub(super) interface: DXGI_FORMAT,
}

impl Layers {
    /// Those for the window as it is. (It has another size only once the card is through with all that was.)
    pub(super) fn of<'a>(had: &'a mut Option<Layers>, device: &ID3D12Device, chain: &Chain) -> Result<&'a Layers, String> {
        // (Eight bits are little for the light of an HDR screen.)
        let interface = if chain.white > 0.0 { DXGI_FORMAT_R16G16B16A16_FLOAT } else { DXGI_FORMAT_R8G8B8A8_UNORM };
        let (size, format) = (chain.size, chain.format);
        let fits = had.take().filter(|l| (l.size, l.format, l.interface) == (size, format, interface));
        let layers = match fits {
            Some(layers) => layers,
            None => {
                let texture = |format| generate::texture(device, &generate::plain(size, format, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET));
                let both = [texture(format)?, texture(interface)?];
                let desc = D3D12_DESCRIPTOR_HEAP_DESC { Type: D3D12_DESCRIPTOR_HEAP_TYPE_RTV, NumDescriptors: 2, ..Default::default() };
                // SAFETY: plain creations, and views of live textures in a heap that has room for them.
                let (views, places) = unsafe {
                    let views: ID3D12DescriptorHeap = device.CreateDescriptorHeap(&desc).map_err(err("views of what Streamline is given"))?;
                    let first = views.GetCPUDescriptorHandleForHeapStart().ptr;
                    let step = device.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV) as usize;
                    let places = [0, 1].map(|i| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: first + step * i });
                    both.iter().zip(places).for_each(|(texture, place)| device.CreateRenderTargetView(texture, None, place));
                    (views, places)
                };
                Layers { both, places, _views: views, size, format, interface }
            }
        };
        Ok(had.insert(layers))
    }

    pub(super) fn formats(&self, of: &Between) -> Formats {
        Formats { window: self.format, movements: of.movements, depth: of.depth, interface: self.interface }
    }

    /// Streamline copies both in `list`.
    ///
    /// # Safety
    /// `list` is open, and both are at home in it and live until it has run.
    pub(super) unsafe fn tells(&self, frame: u64, list: &ID3D12GraphicsCommandList7) -> Result<(), String> {
        let [scene, above] = &self.both;
        let tags = [Tag { is: Is::Scene, texture: scene, size: self.size }, Tag { is: Is::Interface, texture: above, size: self.size }];
        // SAFETY: the caller's.
        unsafe { streamline::tag(frame, list, &tags) }
    }
}

/// Whether it does what it is told.
#[derive(Default)]
pub(super) struct Watch {
    /// Presents one after the other that it made nothing to, though it was told to.
    idle: u32,
    /// How often it was switched off and on again since it made something.
    tries: u32,
    status: u32,
    said: bool,
}

/// What is to be done about it.
#[derive(Debug, PartialEq, Eq)]
enum Then {
    Nothing,
    /// It is switched off, and on again with the next frame.
    Again,
    /// Ours makes the pictures from now on.
    Ours,
}

impl Watch {
    /// So many presents without a generated picture, and something is wrong. (Its libraries take their time over the first.)
    const PATIENCE: u32 = 90;
    const TRIES: u32 = 3;

    /// It showed `shown` pictures to a frame it was to make some to. `front`: the window is in front. (Behind others it rests.)
    fn one(&mut self, shown: u32, front: bool) -> Then {
        if shown > 1 {
            (self.idle, self.tries) = (0, 0);
        } else if front {
            self.idle += 1;
        }
        if self.idle < Self::PATIENCE {
            return Then::Nothing;
        }
        self.idle = 0;
        self.tries += 1;
        if self.tries > Self::TRIES { Then::Ours } else { Then::Again }
    }

    /// Behind a present of a frame's own picture on the window `window`, for which it was told to make some: how many it showed besides.
    pub(super) fn looks(&mut self, window: usize) -> u32 {
        let Some(state) = streamline::state() else { return 0 };
        if std::mem::replace(&mut self.status, state.status) != state.status {
            match state.trouble() {
                Some(why) => tracing::warn!("Streamline: it makes no pictures: {why}"),
                None => tracing::info!("Streamline: all is well again"),
            }
        }
        if state.shown > 1 && !std::mem::replace(&mut self.said, true) {
            tracing::info!("Streamline: the first generated pictures are shown: {}x, the interface laid over them as it is", state.shown);
        }
        // SAFETY: a plain question.
        let front = unsafe { GetForegroundWindow() }.0 as usize == window;
        match self.one(state.shown, front) {
            Then::Nothing => {}
            Then::Again => {
                tracing::warn!("Streamline: it showed no generated picture for {} frames: off, and on again", Self::PATIENCE);
                streamline::off();
            }
            Then::Ours => streamline::fails(&state.trouble().unwrap_or_else(|| "none came, and it does not say why".into())),
        }
        state.shown.saturating_sub(1)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_is_tried_again_three_times_and_then_ours_does_it() {
        let mut watch = Watch::default();
        let mut until = |watch: &mut Watch| (1..).map(|n| (n, watch.one(1, true))).find(|(_, then)| *then != Then::Nothing).unwrap();
        for _ in 0..Watch::TRIES {
            assert_eq!(until(&mut watch), (Watch::PATIENCE, Then::Again));
        }
        assert_eq!(until(&mut watch), (Watch::PATIENCE, Then::Ours));
        // One that came, and all is as at the beginning; behind other windows nothing is wrong.
        assert_eq!((watch.one(4, true), watch.tries), (Then::Nothing, 0));
        assert!((0..500).all(|_| watch.one(1, false) == Then::Nothing));
    }
}
