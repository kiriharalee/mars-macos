use std::{env, fs, path::PathBuf};
fn main() {
    if env::var("CARGO_CFG_TARGET_OS").unwrap() != "windows" {
        return;
    }
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../.build-tools/scintilla");
    let header = root.join("include/Scintilla.h");
    println!("cargo:rerun-if-changed={}", header.display());
    let mut api = String::new();
    for line in fs::read_to_string(header)
        .expect("Run windows/build.ps1 to prepare Scintilla")
        .lines()
    {
        let mut it = line.split_whitespace();
        if it.next() != Some("#define") {
            continue;
        }
        if let (Some(name), Some(value)) = (it.next(), it.next()) {
            if (name.starts_with("SCI_") || name.starts_with("SCN_"))
                && value.parse::<u32>().is_ok()
            {
                api.push_str(&format!("pub const {name}:u32={value};\n"));
            }
        }
    }
    fs::write(
        PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("sci.rs"),
        api,
    )
    .unwrap();
    println!(
        "cargo:rustc-link-search=native={}",
        root.join("bin").display()
    );
    println!("cargo:rustc-link-lib=static=libscintilla");
    for lib in ["imm32", "oleaut32", "advapi32", "ole32", "gdi32", "user32"] {
        println!("cargo:rustc-link-lib={lib}");
    }
    if cfg!(windows) {
        println!(
            "cargo:rustc-link-arg={}/mars.res",
            env!("CARGO_MANIFEST_DIR")
        );
        println!("cargo:rerun-if-changed=mars.res");
    }
}
