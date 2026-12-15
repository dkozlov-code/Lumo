fn main() {
    if std::env::var("CARGO_CFG_TARGET_OS").unwrap() == "macos" {
        println!("cargo:rerun-if-changed=src/Pet.m");
        println!("cargo:rerun-if-changed=src/Chat.inc");
        println!("cargo:rerun-if-changed=src/Anchors.inc");
        cc::Build::new()
            .file("src/Pet.m")
            .flag("-fobjc-arc")
            .flag("-fblocks")
            .compile("pet");
        for framework in [
            "ServiceManagement",
            "AppKit",
            "QuartzCore",
            "SceneKit",
            "CoreGraphics",
        ] {
            println!("cargo:rustc-link-lib=framework={framework}");
        }
    }
}
