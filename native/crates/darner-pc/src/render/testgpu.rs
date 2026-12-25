//! The card for the renderer's tests: a device, a direct queue, and buffers read and written through it.
use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_12_1;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

pub(crate) struct Gpu {
    pub(crate) device: ID3D12Device,
    pub(crate) queue: ID3D12CommandQueue,
}

pub(crate) fn committed(device: &ID3D12Device, heap: D3D12_HEAP_TYPE, bytes: u64, flags: D3D12_RESOURCE_FLAGS) -> ID3D12Resource {
    let mut r: Option<ID3D12Resource> = None;
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: bytes,
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        Flags: flags,
        ..Default::default()
    };
    let state = match heap {
        D3D12_HEAP_TYPE_READBACK => D3D12_RESOURCE_STATE_COPY_DEST,
        D3D12_HEAP_TYPE_UPLOAD => D3D12_RESOURCE_STATE_GENERIC_READ,
        _ => D3D12_RESOURCE_STATE_COMMON,
    };
    // SAFETY: a plain creation.
    unsafe { device.CreateCommittedResource(&D3D12_HEAP_PROPERTIES { Type: heap, ..Default::default() }, D3D12_HEAP_FLAG_NONE, &desc, state, None, &mut r) }
        .expect("a buffer");
    r.expect("a buffer")
}

/// The renderer is for NVIDIA's cards, and so are its tests. With that card gone Windows gives the next one (the graphics in the processor) without a
/// word: what is measured there is wrong, and what passes there says nothing.
fn only_on_nvidias(device: &ID3D12Device) {
    use windows::Win32::Graphics::Dxgi::{CreateDXGIFactory2, DXGI_CREATE_FACTORY_FLAGS, IDXGIAdapter1, IDXGIFactory6};
    // SAFETY: plain questions about the device's own adapter.
    let said = unsafe {
        let factory: IDXGIFactory6 = CreateDXGIFactory2(DXGI_CREATE_FACTORY_FLAGS(0)).expect("a factory");
        factory.EnumAdapterByLuid::<IDXGIAdapter1>(device.GetAdapterLuid()).and_then(|a| a.GetDesc1()).expect("the device's card")
    };
    let name = String::from_utf16_lossy(&said.Description);
    assert_eq!(said.VendorId, super::driver_profile::NVIDIA, "these tests are for NVIDIA's cards, and Windows gave {}", name.trim_end_matches('\0'));
}

/// A device the debug layer watches. The layer has to be of the same make as Direct3D itself, and Windows' own two need not be: then there is no device, and
/// a test that passes by without one has watched nothing. So this is one or nothing, and `HUSTLER_D3D_LAYERS` names a folder with both of one make
/// (`D3D12Core.dll`, `d3d12SDKLayers.dll`, version [`MAKE`]).
fn watched() -> ID3D12Device {
    const MAKE: u32 = 620;
    let mut device: Option<ID3D12Device> = None;
    // SAFETY: plain creations.
    unsafe {
        if let Ok(folder) = std::env::var("HUSTLER_D3D_LAYERS") {
            let mut all: Option<ID3D12SDKConfiguration1> = None;
            D3D12GetInterface(&CLSID_D3D12SDKConfiguration, &mut all).expect("a choice of Direct3Ds");
            let folder = std::ffi::CString::new(format!("{}\\", folder.trim_end_matches('\\'))).expect("a folder");
            let made: ID3D12DeviceFactory =
                all.expect("a choice").CreateDeviceFactory(MAKE, windows::core::PCSTR(folder.as_ptr().cast())).expect("the Direct3D in HUSTLER_D3D_LAYERS");
            let debug: ID3D12Debug1 = made.GetConfigurationInterface(&CLSID_D3D12Debug).expect("the debug layer in HUSTLER_D3D_LAYERS");
            debug.EnableDebugLayer();
            made.CreateDevice(None, D3D_FEATURE_LEVEL_12_1, &mut device).expect("a device that is watched");
        } else {
            let mut debug: Option<ID3D12Debug1> = None;
            D3D12GetDebugInterface(&mut debug).expect("Windows' debug layer");
            debug.expect("Windows' debug layer").EnableDebugLayer();
            D3D12CreateDevice(None, D3D_FEATURE_LEVEL_12_1, &mut device).expect("no device with Windows' debug layer: name another in HUSTLER_D3D_LAYERS");
        }
    }
    let device = device.expect("a device");
    device.cast::<ID3D12InfoQueue>().expect("the debug layer watches the device");
    device
}

impl Gpu {
    /// `None` without a card (the test passes by).
    pub(crate) fn get() -> Option<Gpu> {
        // SAFETY: plain creations.
        unsafe {
            let device = if std::env::var("HUSTLER_D3D_DEBUG").is_ok_and(|v| v == "1") {
                watched()
            } else {
                let mut device: Option<ID3D12Device> = None;
                D3D12CreateDevice(None, D3D_FEATURE_LEVEL_12_1, &mut device).ok()?;
                device?
            };
            only_on_nvidias(&device);
            super::cvv::tried(&device);
            let queue = device.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC { Type: D3D12_COMMAND_LIST_TYPE_DIRECT, ..Default::default() }).ok()?;
            Some(Gpu { device, queue })
        }
    }

    /// Records with `f`, runs it and waits for it.
    pub(crate) fn run(&self, f: impl FnOnce(&ID3D12GraphicsCommandList7)) {
        // SAFETY: a list of our own, run to its end before its allocator goes.
        unsafe {
            let a: ID3D12CommandAllocator = self.device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).expect("allocator");
            let l: ID3D12GraphicsCommandList = self.device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &a, None).expect("list");
            let l: ID3D12GraphicsCommandList7 = l.cast().expect("list 7");
            f(&l);
            l.Close().unwrap_or_else(|e| panic!("the list does not close: {e}; {}", self.complaints().join(" | ")));
            self.execute(&l);
        }
    }

    /// Runs a closed list and waits for it.
    pub(crate) fn execute(&self, l: &ID3D12GraphicsCommandList7) {
        // SAFETY: the caller's list; nothing goes before it has run.
        super::mapper::tests::before(&self.device, &self.queue);
        unsafe {
            self.queue.ExecuteCommandLists(&[Some(l.cast().expect("a list"))]);
            let fence: ID3D12Fence = self.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).expect("fence");
            self.queue.Signal(&fence, 1).expect("signal");
            fence.SetEventOnCompletion(1, Default::default()).expect("wait");
            self.device.GetDeviceRemovedReason().expect("the device is there");
        }
    }

    /// What the debug layer has said since the last call (warnings and errors), and why the device went if it did. Empty without the layer.
    pub(crate) fn complaints(&self) -> Vec<String> {
        let mut all = Vec::new();
        // SAFETY: plain queries of the info queue; a message is read into memory of the size it asks for, aligned for it.
        unsafe {
            if let Ok(q) = self.device.cast::<ID3D12InfoQueue>() {
                for i in 0..q.GetNumStoredMessages() {
                    let mut len = 0usize;
                    let _ = q.GetMessage(i, None, &mut len);
                    let mut memory = vec![0u64; len.div_ceil(8)];
                    let m = memory.as_mut_ptr().cast::<D3D12_MESSAGE>();
                    if q.GetMessage(i, Some(m), &mut len).is_ok() && (*m).Severity.0 <= D3D12_MESSAGE_SEVERITY_WARNING.0 {
                        let said = String::from_utf8_lossy(std::slice::from_raw_parts((*m).pDescription, (*m).DescriptionByteLength.saturating_sub(1)));
                        // (Advice about a newer way to ask, given at every question: no fault.)
                        if !said.contains("CheckFeatureSupport is superseded") {
                            all.push(said.chars().take(900).collect());
                        }
                    }
                }
                q.ClearStoredMessages();
            }
            if let Err(e) = self.device.GetDeviceRemovedReason() {
                all.push(format!("the device is gone: {e}"));
            }
        }
        all
    }

    /// Copies rows of `pitch` bytes from a buffer into a texture at home, or from it.
    pub(crate) fn copy_rows(&self, texture: &ID3D12Resource, buffer: &ID3D12Resource, format: DXGI_FORMAT, size: [u32; 2], pitch: u32, into: bool) {
        let whole = |r: &ID3D12Resource, kind, what| D3D12_TEXTURE_COPY_LOCATION {
            // SAFETY: a borrowed pointer nobody releases.
            pResource: unsafe { std::mem::transmute_copy(r) },
            Type: kind,
            Anonymous: what,
        };
        let rows = D3D12_PLACED_SUBRESOURCE_FOOTPRINT {
            Offset: 0,
            Footprint: D3D12_SUBRESOURCE_FOOTPRINT { Format: format, Width: size[0], Height: size[1], Depth: 1, RowPitch: pitch },
        };
        let t = whole(texture, D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX, D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 });
        let b = whole(buffer, D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT, D3D12_TEXTURE_COPY_LOCATION_0 { PlacedFootprint: rows });
        let (to, from) = if into { (&t, &b) } else { (&b, &t) };
        // SAFETY: the caller's rows lie inside the buffer.
        self.run(|l| unsafe { l.CopyTextureRegion(to, 0, 0, 0, from, None) });
    }

    pub(crate) fn read_buffer(&self, from: &ID3D12Resource, at: u64, len: u64) -> Vec<u8> {
        let to = committed(&self.device, D3D12_HEAP_TYPE_READBACK, len, D3D12_RESOURCE_FLAG_NONE);
        // SAFETY: a copy inside both buffers; read when it has run.
        unsafe {
            self.run(|l| l.CopyBufferRegion(&to, 0, from, at, len));
            let mut p = std::ptr::null_mut();
            to.Map(0, None, Some(&mut p)).expect("mapped");
            std::slice::from_raw_parts(p.cast::<u8>(), len as usize).to_vec()
        }
    }

    pub(crate) fn write_buffer(&self, to: &ID3D12Resource, at: u64, bytes: &[u8]) {
        let from = committed(&self.device, D3D12_HEAP_TYPE_UPLOAD, bytes.len() as u64, D3D12_RESOURCE_FLAG_NONE);
        // SAFETY: as above.
        unsafe {
            let mut p = std::ptr::null_mut();
            from.Map(0, None, Some(&mut p)).expect("mapped");
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), p.cast::<u8>(), bytes.len());
            self.run(|l| l.CopyBufferRegion(to, at, &from, 0, bytes.len() as u64));
        }
    }
}

/// The layer has to see what is wrong, or its silence says nothing.
#[test]
fn the_layer_sees_what_is_wrong() {
    if std::env::var("HUSTLER_D3D_DEBUG").is_ok_and(|v| v == "1") {
        let gpu = Gpu::get().expect("a card");
        let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, 1024, D3D12_RESOURCE_FLAG_NONE);
        let wrong = D3D12_BUFFER_BARRIER {
            SyncBefore: D3D12_BARRIER_SYNC_ALL,
            SyncAfter: D3D12_BARRIER_SYNC_COPY,
            AccessBefore: D3D12_BARRIER_ACCESS_COMMON,
            AccessAfter: D3D12_BARRIER_ACCESS_RENDER_TARGET,
            // SAFETY: a borrowed pointer nobody releases.
            pResource: unsafe { std::mem::transmute_copy(&buffer) },
            Offset: 0,
            Size: u64::MAX,
        };
        let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_BUFFER, NumBarriers: 1, Anonymous: D3D12_BARRIER_GROUP_0 { pBufferBarriers: &wrong } };
        // SAFETY: a list that never runs; the description lives for the call.
        let closed = unsafe {
            let a: ID3D12CommandAllocator = gpu.device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).expect("allocator");
            let l: ID3D12GraphicsCommandList = gpu.device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &a, None).expect("list");
            let l: ID3D12GraphicsCommandList7 = l.cast().expect("list 7");
            l.Barrier(&[group]);
            l.Close()
        };
        println!("the list closes: {closed:?}");
        let said = gpu.complaints();
        println!("the layer says: {said:?}");
        assert!(!said.is_empty(), "the debug layer lets a wrong barrier pass");
    }
}
