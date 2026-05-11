// swift-tools-version:5.9
import PackageDescription

// Cross-platform Apple build of welle.io's DAB+ backend.
// macOS + iOS + iPadOS targets share the same C++ sources.
// Zero external dependencies: faad2, mpg123, kiss_fft, fec are all bundled
// inside welle.io/src/libs/ and compiled into this static library.

let mpg123Sources: [String] = [
    "compat.c", "compat_str.c", "parse.c", "frame.c", "format.c",
    "dct64.c", "equalizer.c", "id3.c", "icy.c", "icy2utf8.c",
    "optimize.c", "readers.c", "tabinit.c", "libmpg123.c", "index.c",
    "layer1.c", "layer2.c", "layer3.c", "dither.c", "feature.c",
    "synth.c", "synth_real.c", "ntom.c", "synth_8bit.c",
    "synth_s32.c", "stringbuf.c",
].map { "welle/libs/mpg123/\($0)" }

let faad2Sources: [String] = [
    "bits.c", "cfft.c", "common.c", "decoder.c", "drc.c", "drm_dec.c",
    "error.c", "filtbank.c", "hcr.c", "huffman.c", "ic_predict.c",
    "is.c", "lt_predict.c", "mdct.c", "mp4.c", "ms.c", "output.c",
    "pns.c", "ps_dec.c", "ps_syntax.c", "pulse.c", "rvlc.c",
    "sbr_dct.c", "sbr_dec.c", "sbr_e_nf.c", "sbr_fbt.c", "sbr_hfadj.c",
    "sbr_hfgen.c", "sbr_huff.c", "sbr_qmf.c", "sbr_syntax.c",
    "sbr_tf_grid.c", "specrec.c", "ssr.c", "ssr_fb.c", "ssr_ipqf.c",
    "syntax.c", "tns.c",
].map { "welle/libs/faad2/libfaad/\($0)" }

let fecSources: [String] = [
    "welle/libs/fec/init_rs_char.c",
    "welle/libs/fec/encode_rs_char.c",
    "welle/libs/fec/decode_rs_char.c",
]

let inputSources: [String] = [
    "welle/input/rtl_tcp.cpp",
    "welle/input/raw_file.cpp",
    "welle/input/null_device.cpp",
    "welle/input/input_factory.cpp",
]

let welleCoreSources: [String] =
    ["WelleCore.cpp"]
    + ["welle/backend", "welle/various"]    // whole directories
    + ["welle/libs/kiss_fft/kiss_fft.c"]
    + fecSources
    + mpg123Sources
    + faad2Sources
    + inputSources

let package = Package(
    name: "WelleSwift",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
    ],
    products: [
        .library(name: "WelleCore",  targets: ["WelleCore"]),
        .library(name: "WelleRadio", targets: ["WelleRadio"]),
        .executable(name: "WelleSwiftDemo", targets: ["WelleSwiftDemo"]),
    ],
    targets: [
        .target(
            name: "WelleCore",
            path: "Sources/WelleCore",
            sources: welleCoreSources,
            publicHeadersPath: "include",
            cSettings: [
                .define("KISSFFT"),
                .define("OPT_GENERIC"),
                .define("HAVE_CONFIG_H"),
                .define("DABLIN_AAC_FAAD2", to: "1"),
                .headerSearchPath("welle"),
                .headerSearchPath("welle/backend"),
                .headerSearchPath("welle/various"),
                .headerSearchPath("welle/input"),
                .headerSearchPath("welle/libs"),
                .headerSearchPath("welle/libs/kiss_fft"),
                .headerSearchPath("welle/libs/fec"),
                .headerSearchPath("welle/libs/mpg123"),
                .headerSearchPath("welle/libs/faad2"),
                .headerSearchPath("welle/libs/faad2/include"),
                .headerSearchPath("welle/libs/faad2/libfaad"),
                .headerSearchPath("welle/libs/faad2/libfaad/codebook"),
            ],
            cxxSettings: [
                .define("KISSFFT"),
                .define("DABLIN_AAC_FAAD2", to: "1"),
                .headerSearchPath("welle"),
                .headerSearchPath("welle/backend"),
                .headerSearchPath("welle/various"),
                .headerSearchPath("welle/input"),
                .headerSearchPath("welle/libs"),
                .headerSearchPath("welle/libs/kiss_fft"),
                .headerSearchPath("welle/libs/fec"),
                .headerSearchPath("welle/libs/faad2"),
                .headerSearchPath("welle/libs/faad2/include"),
                .headerSearchPath("welle/libs/faad2/libfaad"),
            ]
        ),
        .target(
            name: "WelleRadio",
            dependencies: ["WelleCore"],
            path: "Sources/WelleRadio"
        ),
        .executableTarget(
            name: "WelleSwiftDemo",
            dependencies: ["WelleCore", "WelleRadio"],
            path: "Sources/WelleSwiftDemo"
        ),
    ],
    cxxLanguageStandard: .cxx17
)
