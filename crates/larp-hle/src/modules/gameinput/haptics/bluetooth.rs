//! The haptics and the controller speaker over Bluetooth.
//!
//! Over USB both are a sound card; over Bluetooth the DualSense has none, and
//! takes them inside its output reports, as a PS5 sends them:
//!
//! - `0x32` (142 bytes): one block of haptics, 32 stereo frames of signed
//!   8-bit samples at 3 kHz (10.667 ms);
//! - `0x39` (547 bytes): two blocks of haptics and two Opus frames for the
//!   speaker (48 kHz stereo, CELT, 200 bytes each). The pad plays an Opus frame
//!   of 480 samples per block, so each holds 512 of ours.
//!
//! Each starts with the stream's settings (packet `0x11`) and ends in the CRC
//! of every Bluetooth output report. The reports go out evenly on a clock of
//! our own, only while there is something to hear or feel.
//!
//! The report layouts, the buffer depths and the timing follow
//! vingt-2/dualsense-companion (MIT), which measured them on Windows; the
//! haptics report was first worked out by egormanga/SAxense.

use std::time::Duration;

/// Mixer frames in a block of haptics, and its stereo frames at 3 kHz.
const BLOCK: usize = 512;
const STEP: usize = 16;
const BLOCK_BYTES: usize = BLOCK / STEP * 2;
/// A block's time.
const PERIOD: Duration = Duration::from_nanos(10_666_667);
/// An Opus frame: samples and bytes.
const OPUS_FRAME: usize = 480;
const OPUS_BYTES: usize = 200;

const HAPTICS_SIZE: usize = 142;
const PAIR_SIZE: usize = 547;
/// The pad's haptics buffer, about in ms (`LARP_DS_BT_BUFFER`).
const DEPTH: u8 = 0x20;
/// The PS5's settings for `0x39`, before the speaker's buffer.
const PAIR_SETTINGS: [u8; 3] = [0x51, 0x1F, 0x62];

/// What is sent: the less a link carries, the further down.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Level {
    /// The pad's buffers, haptics and speaker: deeper ones ride out longer
    /// stalls, for more delay.
    haptics: u8,
    /// None leaves the speaker's sounds on the normal output (the reports are
    /// then a quarter as long).
    speaker: Option<u8>,
}

const LEVELS: [Level; 3] = [
    Level { haptics: DEPTH, speaker: Some(0x3C) },
    Level { haptics: 0x40, speaker: Some(0x50) },
    Level { haptics: 0x40, speaker: None },
];

/// The Bluetooth adapter, as its driver describes it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Adapter {
    /// The Bluetooth SIG's company number.
    maker: u16,
    /// The core specification's: 6 is 4.0, 9 is 5.0, 12 is 5.3.
    version: u8,
    /// Its fastest packets for classic Bluetooth, in Mbit/s.
    mbit: u8,
}

impl Adapter {
    /// From a `BTH_LOCAL_RADIO_INFO`: a `BTH_DEVICE_INFO`, flags (u32), HCI
    /// revision (u16) and version (u8), then LMP features (u64), maker and
    /// LMP revision (u16) and LMP version (u8), aligned or packed by its size.
    fn read(info: &[u8]) -> Option<Adapter> {
        let features = match info.len() {
            296 => 280,
            292 => 279,
            280 => 267,
            _ => return None,
        };
        let bits = u64::from_le_bytes(info[features..features + 8].try_into().ok()?);
        let maker = u16::from_le_bytes([info[features + 8], info[features + 9]]);
        let version = info[features + 12];
        // Enhanced data rate at 2 and at 3 Mbit/s.
        let mbit = match (bits >> 25 & 1, bits >> 26 & 1) {
            (0, _) => 1,
            (_, 0) => 2,
            _ => 3,
        };
        (bits != 0 && (1..=32).contains(&version)).then_some(Adapter { maker, version, mbit })
    }

    /// Where to start among [`LEVELS`]. Every adapter has the rate on paper
    /// (the speaker's reports are 0.2 Mbit/s, beside the pad's own 0.5 or so
    /// of input), but at 1 Mbit/s that leaves no room to send one again; one
    /// from before 4.0 starts with the deeper buffers.
    fn level(self) -> usize {
        match self {
            Adapter { mbit: 1, .. } => 2,
            Adapter { version: ..6, .. } => 1,
            _ => 0,
        }
    }

    fn maker_name(self) -> &'static str {
        match self.maker {
            2 => "Intel",
            10 => "Qualcomm (CSR)",
            15 => "Broadcom",
            29 | 69 => "Qualcomm",
            70 => "MediaTek",
            93 => "Realtek",
            _ => "other",
        }
    }
}

fn seal(mut report: Vec<u8>, size: usize) -> Vec<u8> {
    report.resize(size - 4, 0);
    let crc = super::super::playstation::crc32(&[&[0xA2], &report]);
    report.extend_from_slice(&crc.to_le_bytes());
    report
}

/// Report `0x32`: one block of haptics.
fn haptics_report(block: &[u8; BLOCK_BYTES], counter: u8, depth: u8) -> Vec<u8> {
    let mut r = vec![0x32, counter << 4, 0x80 | 0x11, 7, 0xFE, 0, 0, 0, 0, depth, counter];
    r.extend_from_slice(&[0x80 | 0x12, BLOCK_BYTES as u8]);
    r.extend_from_slice(block);
    seal(r, HAPTICS_SIZE)
}

/// Report `0x39`: two Opus frames for the speaker and two blocks of haptics
/// (bit 6 of a packet's id: it holds two of the length given).
fn pair_report(blocks: &[[u8; BLOCK_BYTES]; 2], opus: &[[u8; OPUS_BYTES]; 2], counter: u8, buffer: u8) -> Vec<u8> {
    let mut r = vec![0x39, counter << 4, 0x80 | 0x11, 6, 0x7E];
    r.extend_from_slice(&PAIR_SETTINGS);
    r.extend_from_slice(&[buffer, counter.wrapping_mul(2)]);
    r.extend_from_slice(&[0xC0 | 0x15, OPUS_BYTES as u8]);
    r.extend_from_slice(opus.as_flattened());
    r.extend_from_slice(&[0xC0 | 0x12, BLOCK_BYTES as u8]);
    r.extend_from_slice(blocks.as_flattened());
    seal(r, PAIR_SIZE)
}

/// How much stronger the haptics go out over Bluetooth than over USB, where
/// the same samples feel stronger: in percent, `dualsense-bt-haptics.txt`
/// beside the program or `LARP_DS_BT_HAPTICS`.
const STRENGTH: f32 = 2.0;

/// A strength in percent, from 25 to 500.
fn parse_strength(text: &str) -> Option<f32> {
    let text = text.trim().trim_start_matches('\u{feff}').trim_end_matches('%').trim();
    text.parse::<f32>().ok().filter(|p| p.is_finite()).map(|percent| percent.clamp(25.0, 500.0) / 100.0)
}

/// The strength `LARP_DS_BT_HAPTICS` or the file asks for, else [`STRENGTH`].
pub(in super::super) fn strength() -> f32 {
    let asked = std::env::var("LARP_DS_BT_HAPTICS").ok().or_else(|| {
        std::fs::read_to_string(std::env::current_exe().ok()?.with_file_name("dualsense-bt-haptics.txt")).ok()
    });
    asked.as_deref().and_then(parse_strength).unwrap_or(STRENGTH)
}

/// `x` made `strength` times stronger: exact up to half the range, bent from
/// there so that the strongest effects stay apart instead of clipping.
fn boost(x: f32, strength: f32) -> f32 {
    const KNEE: f32 = 0.5;
    let y = (x * strength).abs();
    let y = if strength <= 1.0 || y <= KNEE { y } else { KNEE + (1.0 - KNEE) * ((y - KNEE) / (1.0 - KNEE)).tanh() };
    y.copysign(x)
}

/// A filtered sample as the pad takes it.
fn to_i8(x: f32) -> u8 {
    (x * 127.0).round().clamp(-127.0, 127.0) as i8 as u8
}

/// 512 samples in the time of 480, between neighbours: the last one reads up
/// to sample 511, so blocks join without a step.
fn squeeze(samples: &[f32], out: &mut [f32; OPUS_FRAME * 2]) {
    for (i, frame) in out.chunks_exact_mut(2).enumerate() {
        let at = i * BLOCK;
        let (whole, part) = (at / OPUS_FRAME, (at % OPUS_FRAME) as f32 / OPUS_FRAME as f32);
        let a = samples[whole];
        let b = samples[(whole + 1).min(BLOCK - 1)];
        frame.fill(a + (b - a) * part);
    }
}

/// The speaker's encoder.
struct Voice(opus_pure::OpusEncoder);

impl Voice {
    fn new() -> Result<Voice, String> {
        let mut encoder = opus_pure::OpusEncoder::new(48_000, 2, opus_pure::Application::RestrictedLowDelay)
            .map_err(|e| e.to_string())?;
        encoder.bitrate_bps = (OPUS_BYTES * 8 * 100) as i32;
        encoder.rate_control = opus_pure::RateControl::Cbr;
        encoder.complexity = 5;
        Ok(Voice(encoder))
    }

    fn encode(&mut self, samples: &[f32]) -> Result<[u8; OPUS_BYTES], String> {
        let mut pcm = [0.0; OPUS_FRAME * 2];
        squeeze(samples, &mut pcm);
        let mut out = [0; OPUS_BYTES];
        match self.0.encode(&pcm, OPUS_FRAME, &mut out) {
            Ok(OPUS_BYTES) => Ok(out),
            Ok(n) => Err(format!("an Opus frame of {n} bytes")),
            Err(e) => Err(e.to_string()),
        }
    }
}

/// Mixer frames kept ready beyond a report's own (the mixer works in bursts
/// of 256), and the most: past it the oldest are dropped.
const SPARE: usize = 256;
const MOST_SPARE: usize = 1536;

/// How many of `queued` to drop before a report takes `need`.
fn surplus(queued: usize, need: usize) -> usize {
    if queued > need + MOST_SPARE { queued - need - SPARE } else { 0 }
}

/// Whether a sound that has `queued` frames, the first for `waited`, starts in
/// a report that takes `need`: enough of it is there, or no more is coming.
fn starts(queued: usize, waited: Duration, need: usize) -> bool {
    queued >= need + SPARE || waited.as_secs_f32() * 48_000.0 >= (need + 2 * SPARE) as f32
}

#[cfg(windows)]
pub(super) use stream::play;

#[cfg(windows)]
mod stream {
    use std::sync::atomic::Ordering;
    use std::time::{Duration, Instant};

    use larp_game::settings::ControllerOption;

    use super::super::super::{Feedback, options, playstation, speaker};
    use super::super::{Band, GAIN, LOG, PLAYING, STOPPING, lock};
    use super::{
        Adapter, BLOCK, BLOCK_BYTES, LEVELS, Level, OPUS_BYTES, PAIR_SIZE, PERIOD, SPARE, STEP, Voice, boost, haptics_report, pair_report, strength, starts,
        surplus, to_i8,
    };

    /// Silence sent after the haptics end: the pad plays out what it holds,
    /// and starts a short effect only once some 80 ms are queued.
    const HAPTICS_TAIL: usize = 24;
    /// The same for the speaker (2 s), so that pauses in speech do not switch
    /// between the reports.
    const VOICE_TAIL: usize = 190;
    /// Quieter than this is silence.
    const FLOOR: f32 = 1e-4;
    /// Later than this, the clock starts again from now.
    const LATE: Duration = Duration::from_millis(60);
    /// So many of these and of failed writes in [`WINDOW`], and the stream
    /// goes down a level; past the last, or with so many writes failed in a
    /// row, the pad goes back to plain rumble.
    const MOST_STALLS: u32 = 6;
    const MOST_FAILED: u32 = 8;
    const WINDOW: Duration = Duration::from_secs(10);

    #[derive(Default)]
    struct Stats {
        reports: u32,
        voiced: u32,
        failed: u32,
        stalls: u32,
        short: u32,
        dropped: usize,
        slowest: Duration,
        writing: Duration,
        peak: u8,
    }

    /// Plays on the pad `id` until it goes, or USB takes over: `Ok`. `Err`
    /// when its link does not carry the stream.
    pub(in super::super) fn play(id: u64) -> Result<(), String> {
        let Some(out) = playstation::media_out(id) else {
            return Ok(());
        };
        if out.length() < PAIR_SIZE {
            return Err(format!("its output reports hold {} bytes", out.length()));
        }
        let asked_depth =
            std::env::var("LARP_DS_BT_BUFFER").ok().and_then(|v| v.trim().parse::<u8>().ok()).map(|v| v.clamp(8, 127));
        let level = match playstation::bluetooth_radio() {
            Some((path, info)) => {
                let adapter = Adapter::read(&info);
                // The rest of the answer is the PC's own name and address.
                let tail = info.get(info.len().saturating_sub(24)..).unwrap_or_default();
                let start = adapter.map_or(0, Adapter::level);
                tracing::info!(
                    path,
                    maker = adapter.map_or("unknown", Adapter::maker_name),
                    ?adapter,
                    size = info.len(),
                    tail = format_args!("{tail:02x?}"),
                    start,
                    "haptics: the Bluetooth adapter"
                );
                start
            }
            None => 0,
        };
        // SAFETY: this thread, for as long as it runs.
        unsafe {
            use windows_sys::Win32::System::Threading::{
                GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_HIGHEST,
            };
            SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);
        }
        PLAYING.store(true, Ordering::Release);
        stream(level, asked_depth, || playstation::media_pad() == Some(id), |report| out.write(report))
    }

    /// Sends the stream's reports with `write` while the pad is there.
    pub(super) fn stream(
        mut level: usize,
        asked_depth: Option<u8>,
        there: impl Fn() -> bool,
        mut write: impl FnMut(&[u8]) -> bool,
    ) -> Result<(), String> {
        let mut encoder = Voice::new()?;
        let settings = |level: usize| {
            let Level { haptics, speaker } = LEVELS[level];
            (asked_depth.map_or(haptics, |asked| if level == 0 { asked } else { asked.max(haptics) }), speaker)
        };
        let (mut depth, mut voice_depth) = settings(level);
        tracing::info!(level, depth, speaker = voice_depth.is_some(), "haptics: playing over Bluetooth");

        let mut asked_strength = strength();
        tracing::info!(percent = asked_strength * 100.0, "haptics: strength over Bluetooth (dualsense-bt-haptics.txt)");
        let mut applied = Feedback::current();
        let mut band = Band::new();
        // Reports left for each before it is over: 0 while it is not playing.
        let (mut felt, mut heard) = (0usize, 0usize);
        let (mut felt_since, mut heard_since) = (None::<Instant>, None::<Instant>);
        let mut next: Option<Instant> = None;
        let mut counter = 0u8;
        let mut failed = 0;
        let mut stats = Stats::default();
        let mut window = Instant::now();
        loop {
            if STOPPING.load(Ordering::Acquire) || !there() {
                return Ok(());
            }
            speaker::route(voice_depth.is_some());
            match next {
                Some(at) => {
                    let now = Instant::now();
                    if at > now {
                        std::thread::sleep(at - now);
                    } else if now - at > LATE {
                        stats.stalls += 1;
                        next = Some(now);
                    }
                }
                None => std::thread::sleep(Duration::from_millis(2)),
            }
            let now = Feedback::current();
            if now != applied {
                band.reset();
                felt = 0;
                super::super::clear_pending();
                applied = now;
            }

            // The F10 menu's, at once.
            let strength = options::chosen(ControllerOption::BluetoothHaptics).unwrap_or(asked_strength);
            // What is waiting. Silence is not worth a report.
            let gain = f32::from_bits(GAIN.load(Ordering::Relaxed));
            if voice_depth.is_none() {
                heard = 0;
            } else if heard == 0 {
                let queued = speaker::queued();
                if queued == 0 || speaker::silent(FLOOR) {
                    speaker::drop_oldest(queued);
                    heard_since = None;
                } else if starts(queued, heard_since.get_or_insert_with(Instant::now).elapsed(), 2 * BLOCK) {
                    heard = VOICE_TAIL;
                    heard_since = None;
                    // Haptics going on now leave in reports twice as long: wait
                    // once for what those take more. The pad's buffer holds it.
                    if felt > 0 {
                        let ready = lock().as_ref().map_or(0, |ring| ring.len);
                        let missing = (2 * BLOCK + SPARE).saturating_sub(ready);
                        std::thread::sleep(Duration::from_secs_f32(missing as f32 / 48_000.0));
                        next = Some(Instant::now());
                    }
                }
            }
            let blocks = if heard > 0 { 2 } else { 1 };
            let need = blocks * BLOCK;
            if felt == 0 {
                let mut ring = lock();
                let Some(ring) = ring.as_mut() else {
                    return Ok(());
                };
                if ring.len == 0 || ring.silent(FLOOR / gain.max(1e-3)) {
                    ring.clear();
                    felt_since = None;
                } else if starts(ring.len, felt_since.get_or_insert_with(Instant::now).elapsed(), need) {
                    felt = HAPTICS_TAIL;
                    felt_since = None;
                    band.reset();
                }
            }
            if felt == 0 && heard == 0 {
                next = None;
            } else {
                if next.is_none() {
                    // A stream's count starts at 0, or the pad stretches it.
                    counter = 0;
                    next = Some(Instant::now());
                }
                let mut frames = [[0f32; 2]; 2 * BLOCK];
                if felt > 0 {
                    let mut ring = lock();
                    let Some(ring) = ring.as_mut() else {
                        return Ok(());
                    };
                    let over = surplus(ring.len, need);
                    ring.trim(ring.len - over);
                    stats.dropped += over;
                    let got = ring.pop_into(&mut frames[..need]);
                    // Short while it goes on, not at its end.
                    stats.short += u32::from(got > 0 && got < need);
                }
                let mut blocks_out = [[0u8; BLOCK_BYTES]; 2];
                if felt > 0 {
                    for (n, frame) in frames[..need].iter().enumerate() {
                        let [l, r] = band.push(frame.map(|x| x * gain));
                        if n % STEP == STEP - 1 {
                            let at = n % BLOCK / STEP * 2;
                            blocks_out[n / BLOCK][at] = to_i8(boost(l, strength));
                            blocks_out[n / BLOCK][at + 1] = to_i8(boost(r, strength));
                        }
                    }
                    let loudest = blocks_out.as_flattened().iter().map(|&b| (b as i8).unsigned_abs()).max().unwrap_or(0);
                    stats.peak = stats.peak.max(loudest);
                    // A step of 1 is the mixer's noise.
                    let noise = strength.max(1.0);
                    felt = if f32::from(loudest) > noise { HAPTICS_TAIL } else { felt.saturating_sub(blocks) };
                    if f32::from(loudest) <= noise || !applied.allows() {
                        blocks_out = [[0; BLOCK_BYTES]; 2];
                    }
                }
                let report = if let Some(buffer) = voice_depth.filter(|_| heard > 0) {
                    let over = surplus(speaker::queued(), need);
                    speaker::drop_oldest(over);
                    stats.dropped += over;
                    let mut samples = [0f32; 2 * BLOCK];
                    let got = speaker::drain_into(&mut samples);
                    stats.short += u32::from(got > 0 && got < need);
                    let loud = samples.iter().any(|s| s.abs() > FLOOR);
                    heard = if loud { VOICE_TAIL } else { heard.saturating_sub(blocks) };
                    stats.voiced += 1;
                    let mut opus = [[0; OPUS_BYTES]; 2];
                    for (frame, samples) in opus.iter_mut().zip(samples.chunks_exact(BLOCK)) {
                        *frame = encoder.encode(samples)?;
                    }
                    pair_report(&blocks_out, &opus, counter, buffer)
                } else {
                    haptics_report(&blocks_out[0], counter, depth)
                };
                counter = counter.wrapping_add(1);
                let began = Instant::now();
                let went = write(&report);
                let took = began.elapsed();
                stats.reports += 1;
                stats.writing += took;
                stats.slowest = stats.slowest.max(took);
                if went {
                    failed = 0;
                } else {
                    failed += 1;
                    stats.failed += 1;
                    if failed >= MOST_FAILED {
                        return Err(format!("{failed} reports in a row did not go out"));
                    }
                }
                next = next.map(|at| at + PERIOD * blocks as u32);
            }

            if window.elapsed() >= WINDOW {
                if stats.reports > 0 {
                    let (over, gaps) = speaker::trouble();
                    let trouble = gaps > 0 || stats.failed + stats.stalls + stats.short > 0 || stats.dropped > 0;
                    static QUIET_LINES: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
                    if trouble || LOG.load(Ordering::Relaxed) || QUIET_LINES.fetch_add(1, Ordering::Relaxed) < 30 {
                        tracing::info!(
                            reports = stats.reports,
                            with_speaker = stats.voiced,
                            failed = stats.failed,
                            stalls = stats.stalls,
                            short = stats.short,
                            dropped_ms = stats.dropped as f32 / 48.0,
                            write_ms = stats.writing.as_secs_f32() * 1000.0 / stats.reports as f32,
                            slowest_ms = stats.slowest.as_secs_f32() * 1000.0,
                            haptics_peak = stats.peak,
                            speaker_over = over,
                            speaker_gaps = gaps,
                            "haptics: Bluetooth, the last 10 s"
                        );
                    }
                }
                if stats.stalls + stats.failed >= MOST_STALLS {
                    level += 1;
                    if level >= LEVELS.len() {
                        return Err(format!("{} stalls and {} failed reports in 10 s", stats.stalls, stats.failed));
                    }
                    (depth, voice_depth) = settings(level);
                    tracing::info!(level, depth, speaker = voice_depth.is_some(), "haptics: this Bluetooth link struggles; down a level");
                }
                stats = Stats::default();
                window = Instant::now();
                // The file can be changed while playing.
                let now = super::strength();
                if now != asked_strength {
                    asked_strength = now;
                    tracing::info!(percent = asked_strength * 100.0, "haptics: strength over Bluetooth changed");
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn crc_holds(report: &[u8]) -> bool {
        let (body, crc) = report.split_at(report.len() - 4);
        super::super::super::playstation::crc32(&[&[0xA2], body]).to_le_bytes() == crc
    }

    #[test]
    fn haptics_report_as_the_pad_takes_it() {
        let block: [u8; BLOCK_BYTES] = std::array::from_fn(|i| i as u8);
        let r = haptics_report(&block, 0x12, 0x20);
        assert_eq!(r.len(), 142);
        assert_eq!(r[..13], [0x32, 0x20, 0x91, 7, 0xFE, 0, 0, 0, 0, 0x20, 0x12, 0x92, 64]);
        assert_eq!(r[13..77], block);
        assert!(r[77..138].iter().all(|&b| b == 0));
        assert!(crc_holds(&r));
    }

    #[test]
    fn pair_report_as_the_ps5_sends_it() {
        let blocks = [[1; BLOCK_BYTES], [2; BLOCK_BYTES]];
        let opus = [[3; OPUS_BYTES], [4; OPUS_BYTES]];
        let r = pair_report(&blocks, &opus, 0x81, 0x3C);
        assert_eq!(r.len(), 547);
        assert_eq!(r[..12], [0x39, 0x10, 0x91, 6, 0x7E, 0x51, 0x1F, 0x62, 0x3C, 0x02, 0xD5, 200]);
        assert_eq!((r[12], r[212], r[412], r[413]), (3, 4, 0xD2, 64));
        assert_eq!((r[414], r[478], r[541], r[542]), (1, 2, 2, 0));
        assert!(crc_holds(&r));
    }

    #[test]
    fn a_voice_comes_back_out_of_its_frames() {
        let tone = |n: usize| (n as f32 * 1000.0 * std::f32::consts::TAU / 48_000.0).sin() * 0.5;
        let mut voice = Voice::new().unwrap();
        let mut decoder = opus_pure::OpusDecoder::new(48_000, 2).unwrap();
        let mut out = Vec::new();
        for block in 0..50 {
            let samples: Vec<f32> = (0..BLOCK).map(|i| tone(block * BLOCK + i)).collect();
            let frame = voice.encode(&samples).unwrap();
            let mut pcm = vec![0f32; OPUS_FRAME * 2];
            let n = decoder.decode(&frame, OPUS_FRAME, &mut pcm).unwrap();
            assert_eq!(n, OPUS_FRAME);
            out.extend(pcm.chunks_exact(2).map(|f| f[1]));
        }
        // 1 kHz of ours is 1066.7 Hz in the frames, which the pad plays in
        // 16/15 of their time. Best fit at that pitch, past the start.
        let settled = &out[4800..];
        let (mut s, mut c) = (0f64, 0f64);
        for (i, &x) in settled.iter().enumerate() {
            let a = i as f64 * (16_000.0 / 15.0) * std::f64::consts::TAU / 48_000.0;
            s += f64::from(x) * a.sin();
            c += f64::from(x) * a.cos();
        }
        let level = 2.0 * (s * s + c * c).sqrt() / settled.len() as f64;
        assert!((0.47..0.53).contains(&level), "{level}");
        let power = settled.iter().map(|&x| f64::from(x).powi(2)).sum::<f64>() / settled.len() as f64;
        let rest = (power - level * level / 2.0).max(0.0).sqrt();
        assert!(rest < 0.02, "noise {rest}");
    }

    #[test]
    fn the_adapter_sets_the_start() {
        let info = |size: usize, at: usize, features: u64, version: u8| {
            let mut info = vec![0u8; size];
            info[at..at + 8].copy_from_slice(&features.to_le_bytes());
            info[at + 8..at + 10].copy_from_slice(&2u16.to_le_bytes());
            info[at + 12] = version;
            info
        };
        let modern = Adapter { maker: 2, version: 12, mbit: 3 };
        // Intel's features as its adapters answer them.
        let features = 0x877b_ffdb_fe0f_febf;
        assert_eq!(Adapter::read(&info(296, 280, features, 12)), Some(modern));
        assert_eq!(Adapter::read(&info(292, 279, features, 12)), Some(modern));
        assert_eq!(modern.level(), 0);
        let slow = Adapter::read(&info(296, 280, features & !(3 << 25), 12)).unwrap();
        assert_eq!((slow.mbit, slow.level()), (1, 2));
        assert_eq!(Adapter { version: 4, ..modern }.level(), 1);
        assert_eq!(Adapter::read(&[]), None);
        assert_eq!(Adapter::read(&[0; 296]), None);
    }

    #[test]
    fn queues_start_and_stay_short() {
        assert!(!starts(512, Duration::ZERO, 512));
        assert!(starts(768, Duration::ZERO, 512));
        assert!(starts(256, Duration::from_millis(25), 512));
        assert_eq!(surplus(2048, 512), 0);
        assert_eq!(surplus(2049, 512), 2049 - 768);
    }

    #[test]
    fn the_strength_lifts_weak_effects_and_never_clips() {
        assert_eq!(parse_strength("\u{feff}250%\r\n"), Some(2.5));
        assert_eq!(parse_strength("9000"), Some(5.0));
        assert_eq!(parse_strength("strong"), None);
        assert_eq!(boost(0.2, 2.0), 0.4);
        assert_eq!(boost(-0.2, 2.0), -0.4);
        assert_eq!(boost(0.9, 1.0), 0.9);
        let mut last = 0.0;
        for i in 0..=100 {
            let y = boost(i as f32 / 100.0, 2.0);
            assert!(y >= last && y <= 1.0, "{i} {y}");
            last = y;
        }
        assert!(last > 0.95);
    }

    #[test]
    fn samples_round_to_the_nearest_step() {
        assert_eq!(to_i8(1.0) as i8, 127);
        assert_eq!(to_i8(-2.0) as i8, -127);
        assert_eq!(to_i8(0.006) as i8, 1);
        assert_eq!(to_i8(-0.003) as i8, 0);
    }

    /// The sending loop against a pad that only writes down what it is sent:
    /// in a process of its own, for the streams are the module's.
    #[cfg(windows)]
    #[test]
    fn the_loop_sends_what_plays_on_its_clock_and_gives_way() {
        use std::time::Instant;
        const CHILD: &str = "LARP_TEST_BLUETOOTH_LOOP";
        if std::env::var_os(CHILD).is_none() {
            let output = std::process::Command::new(std::env::current_exe().unwrap())
                .args(["--exact", std::thread::current().name().unwrap(), "--nocapture"])
                .env(CHILD, "1")
                .env("LARP_DS_BT_HAPTICS", "100")
                .output()
                .unwrap();
            let text = String::from_utf8_lossy(&output.stdout);
            assert!(output.status.success() && text.contains("1 passed;"), "{text}{}", String::from_utf8_lossy(&output.stderr));
            println!("{text}");
            return;
        }
        use super::super::{GAIN, Ring, lock};
        use std::sync::atomic::Ordering;
        GAIN.store(1f32.to_bits(), Ordering::Relaxed);
        *lock() = Some(Ring::new(4096));
        // The mixer: 1 s haptics, 1 s of both, then nothing for 3.5 s.
        let began = Instant::now();
        let mixer = std::thread::spawn(move || {
            for frame in 0..1031u32 {
                let due = Duration::from_secs_f64(f64::from(frame) * 256.0 / 48_000.0);
                std::thread::sleep(due.saturating_sub(began.elapsed()));
                let tone = |hz: f32| -> Vec<f32> {
                    (0..256).map(|i| ((frame * 256 + i) as f32 * hz * std::f32::consts::TAU / 48_000.0).sin() * 0.5).collect()
                };
                if frame < 375 {
                    let t = tone(100.0);
                    lock().as_mut().unwrap().push(&t, &t);
                }
                let voice = if (187..375).contains(&frame) { tone(400.0) } else { vec![0.0; 256] };
                super::super::super::speaker::push_for_test(&voice);
            }
        });
        let mut sent: Vec<(Duration, Vec<u8>)> = Vec::new();
        stream::stream(0, None, || began.elapsed() < Duration::from_millis(5500), |report| {
            sent.push((began.elapsed(), report.to_vec()));
            true
        })
        .unwrap();
        mixer.join().unwrap();
        assert!(sent.iter().all(|(_, r)| crc_holds(r)));
        let count = |id: u8| sent.iter().filter(|(_, r)| r[0] == id).count();
        let last = sent.last().unwrap().0;
        println!("0x32: {}, 0x39: {}, first {:?}, last {last:?}", count(0x32), count(0x39), sent[0].0);
        // 1 s in blocks, then 1 s and the speaker's 2 s tail in pairs.
        assert!((80..=110).contains(&count(0x32)), "{}", count(0x32));
        assert!((125..=155).contains(&count(0x39)), "{}", count(0x39));
        assert!(last < Duration::from_millis(4600), "goes quiet");
        // On the clock: what went out is as long as the time it took.
        let blocks: u32 = sent.iter().map(|(_, r)| if r[0] == 0x39 { 2 } else { 1 }).sum();
        let (played, took) = (PERIOD * blocks, last - sent[0].0);
        assert!(played.abs_diff(took) < Duration::from_millis(60), "{played:?} {took:?}");
        // The haptics' tone, at its level and without gaps.
        let felt: Vec<f64> = sent
            .iter()
            .flat_map(|(_, r)| if r[0] == 0x39 { &r[414..542] } else { &r[13..77] }.chunks_exact(2).map(|f| f64::from(f[0] as i8)))
            .skip(100)
            .take(5400)
            .collect();
        let (mut s, mut c) = (0.0, 0.0);
        for (i, x) in felt.iter().enumerate() {
            let a = i as f64 * 100.0 * std::f64::consts::TAU / 3000.0;
            s += x * a.sin();
            c += x * a.cos();
        }
        let level = 2.0 * (s * s + c * c).sqrt() / felt.len() as f64;
        let jumps = felt.windows(2).filter(|w| (w[1] - w[0]).abs() > 16.0).count();
        println!("level {level}, jumps {jumps}");
        assert!((58.0..66.0).contains(&level), "{level}");
        // The speaker's voice came through.
        let mut decoder = opus_pure::OpusDecoder::new(48_000, 2).unwrap();
        let mut loud = 0;
        for (_, r) in sent.iter().filter(|(_, r)| r[0] == 0x39) {
            for frame in [&r[12..212], &r[212..412]] {
                let mut pcm = vec![0f32; OPUS_FRAME * 2];
                decoder.decode(frame, OPUS_FRAME, &mut pcm).unwrap();
                let rms = (pcm.iter().map(|x| x * x).sum::<f32>() / pcm.len() as f32).sqrt();
                loud += usize::from((0.3..0.4).contains(&rms));
            }
        }
        assert!((88..=96).contains(&loud), "{loud}");

        // A pad that takes nothing: given up on.
        lock().as_mut().unwrap().push(&[0.5; 2048], &[0.5; 2048]);
        assert!(stream::stream(0, None, || true, |_| false).is_err());
    }
}
