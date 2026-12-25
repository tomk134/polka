/// The oldest DXC our programs are compiled with. Each version makes other code of the same source, and the newest one of the Windows SDK can be
/// years old (1.6 with 10.0.22621). Darner's ready pack is 1.8's: 1.8.2502.11 makes its programs byte for byte.
pub(crate) const OLDEST: (u32, u32) = (1, 8);

/// The version in what `dxc --version` says (`dxcompiler.dll: 1.8 - 1.8.2502.11 (239921522); dxil.dll: 1.8(1.8.2502.11)`): its first two
/// numbers, and the whole of it. None where it says something else.
pub(crate) fn version(said: &str) -> Option<((u32, u32), &str)> {
    let behind = said.split("dxcompiler.dll:").nth(1)?.trim_start();
    let end = behind.find([';', '\r', '\n']).unwrap_or(behind.len());
    let whole = behind[..end].trim();
    let mut numbers = whole.split(|c: char| !c.is_ascii_digit()).map(str::parse);
    match (numbers.next(), numbers.next()) {
        (Some(Ok(major)), Some(Ok(minor))) => Some(((major, minor), whole)),
        _ => None,
    }
}
