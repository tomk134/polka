//! Compiles our own HLSL (`shaders/replace` of Darner) for the programs we wrote ourselves, so that a player's PC needs no compiler.
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::Mutex;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};

#[path = "../../build_support/dxc_path.rs"]
#[allow(dead_code, reason = "Darner's own build uses all of it")]
mod dxc_path;
#[path = "../../build_support/dxc_version.rs"]
mod dxc_version;

fn dxc() -> PathBuf {
    let named = std::env::var_os("DXC").filter(|d| !d.is_empty());
    if let Some(named) = named.as_ref().filter(|n| !dxc_path::is_bare(n)) {
        return named.into();
    }
    let kits = Path::new(r"C:\Program Files (x86)\Windows Kits\10\bin");
    let newest = std::fs::read_dir(kits).into_iter().flatten().flatten().map(|v| v.path().join(r"x64\dxc.exe")).filter(|p| p.is_file()).max();
    if let (None, Some(kit)) = (&named, newest) {
        return kit;
    }
    let name = named.unwrap_or_else(|| "dxc".into());
    let (path, ext) = (std::env::var_os("PATH").unwrap_or_default(), std::env::var("PATHEXT").unwrap_or_default());
    dxc_path::on_path(&name, &path, Some(ext.as_str()), Path::is_file).unwrap_or_else(|| name.into())
}

/// The compiler's version, said in the build's output and by make-pack: programs of another version are other programs. One older than
/// [`dxc_version::OLDEST`] ends the build, as does one that does not say.
fn checked(dxc: &Path) -> String {
    let named = "name one in the environment variable DXC";
    let said = Command::new(dxc).arg("--version").output().unwrap_or_else(|e| panic!("{}: {e}; {named}", dxc.display()));
    let said = String::from_utf8_lossy(&said.stdout).into_owned() + &String::from_utf8_lossy(&said.stderr);
    let (major, minor) = dxc_version::OLDEST;
    let Some((version, whole)) = dxc_version::version(&said) else {
        panic!("{} does not say its version ({:?}): our programs want DXC {major}.{minor} or newer; {named}", dxc.display(), said.trim());
    };
    assert!(version >= dxc_version::OLDEST, "{} is DXC {whole}: our programs want {major}.{minor} or newer; {named}", dxc.display());
    println!("cargo:warning=our programs are compiled by DXC {whole}, {}", dxc.display());
    whole.to_owned()
}

fn main() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../shaders/replace");
    let out = PathBuf::from(std::env::var_os("OUT_DIR").expect("OUT_DIR"));
    let dxc = dxc();
    println!("cargo:rustc-env=DARNER_PACK_DXC={}", checked(&dxc));
    println!("cargo:rerun-if-changed={}", Path::new(env!("CARGO_MANIFEST_DIR")).join("../../build_support/dxc_version.rs").display());
    println!("cargo:rerun-if-changed={}", root.display());
    println!("cargo:rerun-if-env-changed=DXC");
    // (`<hash>.<stage>.hlsl` alone: `.rooted.hlsl` is for lists behind root views, which this port has not.)
    let mut sources: Vec<(String, PathBuf)> = std::fs::read_dir(&root)
        .expect("shaders/replace")
        .flatten()
        .filter_map(|e| Some((e.file_name().to_str()?.strip_suffix(".hlsl")?.to_owned(), e.path())))
        .filter(|(name, _)| name.split('.').count() == 2)
        .collect();
    sources.sort();
    // Each as it is, and those with a `.tabled` file with their views at registers too; one whose list begins with `# alone` that way only.
    let alone = |name: &str| std::fs::read_to_string(root.join(format!("{name}.tabled"))).is_ok_and(|t| t.starts_with("# alone"));
    let mut jobs: Vec<(String, &Path, bool)> = sources.iter().filter(|(name, _)| !alone(name)).map(|(name, from)| (name.clone(), &**from, false)).collect();
    jobs.extend(sources.iter().filter(|(name, _)| root.join(format!("{name}.tabled")).is_file()).map(|(name, from)| (format!("{name}.tabled"), &**from, true)));
    let (next, failed) = (AtomicUsize::new(0), Mutex::new(Vec::new()));
    std::thread::scope(|s| {
        for _ in 0..4 {
            s.spawn(|| {
                while let Some((name, from, tabled)) = jobs.get(next.fetch_add(1, Relaxed)) {
                    let profile = match name.split('.').nth(1).expect("two parts") {
                        "compute" => "cs_6_6",
                        "pixel" => "ps_6_6",
                        "vertex" => "vs_6_6",
                        "mesh" => "ms_6_6",
                        other => panic!("{name}: stage {other}"),
                    };
                    let to = out.join(format!("{name}.dxil"));
                    // (What Darner's ray programs count for its log: nobody binds a place for that here.)
                    let text = std::fs::read_to_string(from).expect("a source");
                    let kept: String = text.lines().filter(|l| !l.trim_start().starts_with("rt_counts.") && !l.contains("rt_counts : register(u252")).map(|l| l.to_owned() + "\n").collect();
                    let source = out.join(format!("{name}.hlsl"));
                    std::fs::write(&source, kept).expect("a source without its counts");
                    let run = Command::new(&dxc)
                        .args(["-nologo", "-T", profile, "-E", "main", "-HV", "2021", "-O3", "-Qstrip_reflect", "-Qstrip_debug", "-DDARNER_VIEW_HEAP_SIZE=1000000u"])
                        .args(tabled.then_some("-DDARNER_PACK_TABLES"))
                        .arg("-I")
                        .arg(&root)
                        .arg(&source)
                        .arg("-Fo")
                        .arg(&to)
                        .output();
                    match run {
                        Ok(run) if run.status.success() => {}
                        Ok(run) => failed.lock().unwrap().push(format!("{name}: {}", String::from_utf8_lossy(&run.stderr))),
                        Err(e) => failed.lock().unwrap().push(format!("{}: {e}; name the compiler in DXC", dxc.display())),
                    }
                }
            });
        }
    });
    let failed = failed.into_inner().unwrap();
    assert!(failed.is_empty(), "our programs:\n{}", failed.join("\n"));
    let mut list = String::from("pub(crate) static OURS: &[Ours] = &[\n");
    for (name, _) in &sources {
        let (hash, stage) = name.split_once('.').expect("two parts");
        // (The form with its views at registers, where the program has one.)
        let tabled = match root.join(format!("{name}.tabled")).is_file() {
            true => format!("Some(include_bytes!({:?}))", out.join(format!("{name}.tabled.dxil"))),
            false => "None".to_owned(),
        };
        let text = |kind: &str| {
            let at = root.join(format!("{name}.{kind}"));
            if at.is_file() { format!("Some(include_str!({at:?}))") } else { "None".to_owned() }
        };
        let alone = alone(name);
        let code = out.join(format!("{name}{}.dxil", if alone { ".tabled" } else { "" }));
        list += &format!("Ours {{ hash: 0x{hash}, stage: {stage:?}, code: include_bytes!({code:?}), views: {}, interface: {}, tabled: {tabled}, registers: {}, alone: {alone} }},\n", text("views"), text("interface"), text("tabled"));
    }
    list += "];\n";
    std::fs::write(out.join("ours.rs"), list).expect("the list of our programs");
}
