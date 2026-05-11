#!/bin/bash
# Builds libwellecore.a from welle.io's C++ backend with zero external deps.
# Pass an SDK type as $1: "macosx" (default) or "iphoneos" or "iphonesimulator".

set -euo pipefail

SDK="${1:-macosx}"
SDK_PATH="$(xcrun --sdk "${SDK}" --show-sdk-path 2>/dev/null || true)"

if [[ -z "${SDK_PATH}" ]]; then
    echo "ERROR: SDK '${SDK}' not found. For iOS targets, install full Xcode."
    exit 1
fi

case "${SDK}" in
    macosx)         TARGET="arm64-apple-macos14.0" ;;
    iphoneos)       TARGET="arm64-apple-ios17.0" ;;
    iphonesimulator)TARGET="arm64-apple-ios17.0-simulator" ;;
    *) echo "Unknown SDK ${SDK}"; exit 1 ;;
esac

echo "=== Building libwellecore.a for ${TARGET} ==="
echo "SDK path: ${SDK_PATH}"

ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="${ROOT}/Sources/WelleCore/welle"   # symlink → welle.io/src
BUILD="${ROOT}/build/${SDK}"
rm -rf "${BUILD}"
mkdir -p "${BUILD}/obj"

DEFINES="-DKISSFFT -DOPT_GENERIC -DHAVE_CONFIG_H -DDABLIN_AAC_FAAD2=1"

INCLUDES=(
    -I "${SRC}"
    -I "${SRC}/backend"
    -I "${SRC}/various"
    -I "${SRC}/input"
    -I "${SRC}/libs"
    -I "${SRC}/libs/kiss_fft"
    -I "${SRC}/libs/fec"
    -I "${SRC}/libs/mpg123"
    -I "${SRC}/libs/faad2"
    -I "${SRC}/libs/faad2/include"
    -I "${SRC}/libs/faad2/libfaad"
    -I "${SRC}/libs/faad2/libfaad/codebook"
)

COMMON_FLAGS=(
    -target "${TARGET}"
    -isysroot "${SDK_PATH}"
    -O2 -fPIC -fvisibility=hidden
    -Wno-everything   # backend has many warnings; we're not the maintainers
    ${DEFINES}
    "${INCLUDES[@]}"
)

# --- Source file list ---

C_SOURCES=(
    "${SRC}/libs/kiss_fft/kiss_fft.c"
    "${SRC}/libs/fec/init_rs_char.c"
    "${SRC}/libs/fec/encode_rs_char.c"
    "${SRC}/libs/fec/decode_rs_char.c"
    "${SRC}/various/wavfile.c"
)

# mpg123 (subset per upstream CMakeLists for portable build)
for f in compat compat_str parse frame format dct64 equalizer id3 icy icy2utf8 \
         optimize readers tabinit libmpg123 index layer1 layer2 layer3 dither \
         feature synth synth_real ntom synth_8bit synth_s32 stringbuf; do
    C_SOURCES+=("${SRC}/libs/mpg123/${f}.c")
done

# faad2 (subset per upstream CMakeLists)
for f in bits cfft common decoder drc drm_dec error filtbank hcr huffman \
         ic_predict is lt_predict mdct mp4 ms output pns ps_dec ps_syntax \
         pulse rvlc sbr_dct sbr_dec sbr_e_nf sbr_fbt sbr_hfadj sbr_hfgen \
         sbr_huff sbr_qmf sbr_syntax sbr_tf_grid specrec ssr ssr_fb ssr_ipqf \
         syntax tns; do
    C_SOURCES+=("${SRC}/libs/faad2/libfaad/${f}.c")
done

# All C++ in backend/, various/ (subset .cpp only), + selected input/, + our shim
CPP_SOURCES=( ${SRC}/backend/*.cpp )
CPP_SOURCES+=( ${SRC}/various/Socket.cpp ${SRC}/various/Xtan2.cpp )
CPP_SOURCES+=( ${SRC}/various/channels.cpp ${SRC}/various/fft.cpp )
CPP_SOURCES+=( ${SRC}/various/profiling.cpp )
CPP_SOURCES+=(
    "${SRC}/input/rtl_tcp.cpp"
    "${SRC}/input/raw_file.cpp"
    "${SRC}/input/null_device.cpp"
    "${SRC}/input/input_factory.cpp"
)
CPP_SOURCES+=( "${ROOT}/Sources/WelleCore/WelleCore.cpp" )

# --- Compile ---

OBJ_FILES=()
total=$(( ${#C_SOURCES[@]} + ${#CPP_SOURCES[@]} ))
i=0

for src in "${C_SOURCES[@]}"; do
    i=$((i+1))
    obj="${BUILD}/obj/$(basename "${src}").o"
    OBJ_FILES+=("${obj}")
    printf "[%d/%d] CC  %s\n" "${i}" "${total}" "$(basename "${src}")"
    xcrun clang "${COMMON_FLAGS[@]}" -std=c11 -c "${src}" -o "${obj}"
done

for src in "${CPP_SOURCES[@]}"; do
    i=$((i+1))
    obj="${BUILD}/obj/$(basename "${src}").o"
    OBJ_FILES+=("${obj}")
    printf "[%d/%d] CXX %s\n" "${i}" "${total}" "$(basename "${src}")"
    xcrun clang++ "${COMMON_FLAGS[@]}" -std=c++17 -c "${src}" -o "${obj}"
done

# --- Archive ---
echo "=== Archiving libwellecore.a ==="
xcrun libtool -static -o "${BUILD}/libwellecore.a" "${OBJ_FILES[@]}"

ls -lh "${BUILD}/libwellecore.a"
echo "Architecture:"
lipo -info "${BUILD}/libwellecore.a"
echo ""
echo "Symbols sample (top exported):"
nm -gU "${BUILD}/libwellecore.a" 2>/dev/null | grep " T _welle_" | head -5
