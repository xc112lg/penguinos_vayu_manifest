#!/usr/bin/env bash
set +x
set -o pipefail
manifest_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
cd -- "${VAYU_BUILD_ROOT:-$manifest_dir/../..}" || exit 1
if [[ ! -f .repo/manifest.xml || ! -f device/xiaomi/vayu/aospa_vayu.mk ]]; then
    echo "Initialize and sync the PenguinOS workspace first." >&2
    exit 1
fi

while IFS=$'\t' read -r project patch base; do
    patch_path="$manifest_dir/patches/$patch"
    if git -C "$project" apply --reverse --check "$patch_path" 2>/dev/null; then
        continue
    fi
    if ! git -C "$project" apply --check "$patch_path"; then
        printf 'Patch %s did not apply to %s. The tested base was %s.\n' "$patch" "$project" "$base" >&2
        exit 1
    fi
    git -C "$project" apply "$patch_path" || exit 1
done < "$manifest_dir/patches/series.tsv"

install_support_file() {
    local source_path="$manifest_dir/files/$1"
    local destination="$2"
    if [[ -e "$destination" ]]; then
        if ! cmp -s "$source_path" "$destination"; then
            printf 'Conflicting support file at %s\n' "$destination" >&2
            return 1
        fi
        return 0
    fi
    mkdir -p -- "$(dirname -- "$destination")" &&
        cp -- "$source_path" "$destination"
}
install_support_file sm8150.Android.bp hardware/qcom-caf/sm8150/Android.bp || exit 1
install_support_file vayu-beans.xml vendor/aospa/products/vayu/beans.xml || exit 1
if [[ ${1:-} == --prepare-only ]]; then
    exit 0
fi

export GIT_TERMINAL_PROMPT=0
export TERM="${TERM:-xterm}"
rbe_script=$(mktemp) || exit 1
trap 'unlink "$rbe_script"' EXIT
curl -fsSL https://raw.githubusercontent.com/xc112lg/lg_releases/refs/heads/main/rbe_env.sh -o "$rbe_script" || exit 1
bash -n "$rbe_script" || exit 1
source "$rbe_script"
unlink "$rbe_script" || exit 1
trap - EXIT
if [[ ${USE_RBE:-} != 1 || ! -x ${RBE_DIR:-}/rewrapper || ! -x ${RBE_DIR:-}/reproxy ]]; then
    echo "The RBE setup did not produce a usable patched reclient." >&2
    exit 1
fi

if [[ ! -d out/vayu-kernel-uapi/include || ! -x out/vayu-headers-obj/scripts/unifdef ]]; then
    mkdir -p out/vayu-headers-obj || exit 1
    PATH="$PWD/prebuilts/clang/host/linux-x86/clang-r563880c/bin:$PATH" \
        make -C kernel/xiaomi/vayu O="$PWD/out/vayu-headers-obj" ARCH=arm64 \
        LLVM=1 CC=clang INSTALL_HDR_PATH="$PWD/out/vayu-kernel-uapi" headers_install -j8 || exit 1
fi

for subdir in sound linux linux/mfd/wcd9xxx; do
    audio_uapi="$PWD/kernel/xiaomi/vayu/techpack/audio/include/uapi/$subdir"
    audio_export="$PWD/out/vayu-kernel-uapi/audio/$subdir"
    mkdir -p "$audio_export" || exit 1
    mapfile -t audio_headers < <(awk '$1 == "header-y" && $2 == "+=" && $3 ~ /\.h$/ { print $3 }' "$audio_uapi/Kbuild")
    if (( ${#audio_headers[@]} == 0 )); then
        exit 1
    fi
    (
        cd out/vayu-headers-obj || exit 1
        sh ../../kernel/xiaomi/vayu/scripts/headers_install.sh "$audio_export" "$audio_uapi" "${audio_headers[@]}"
    ) || exit 1
done

# Keep the device-specific UAPI headers and Qualcomm's legacy multimedia ABI.
python3 - <<'PY' || exit 1
from pathlib import Path
from shutil import copyfile

exports = Path('out/vayu-kernel-uapi')
bionic = Path('bionic/libc/kernel/uapi')
vendor = Path('out/vayu-kernel-uapi/vendor-headers')
legacy_drm = {Path('drm') / name for name in ('drm.h', 'drm_mode.h', 'drm_fourcc.h', 'msm_drm.h')}
legacy_v4l2 = {Path('linux') / name for name in ('videodev2.h', 'v4l2-common.h', 'v4l2-controls.h')}
legacy_audio = {Path('sound') / name for name in ('compress_params.h', 'compress_offload.h')}
legacy_headers = legacy_drm | legacy_v4l2 | legacy_audio
for source in (exports / 'include', exports / 'audio'):
    for header in source.rglob('*.h'):
        relative = header.relative_to(source)
        if relative.parts[0] in ('asm', 'asm-generic'):
            continue
        if relative not in legacy_headers and (bionic / relative).is_file():
            continue
        destination = vendor / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        if not destination.exists() or destination.read_bytes() != header.read_bytes():
            copyfile(header, destination)
PY
ln -sfnT ../../../out/vayu-kernel-uapi/vendor-headers device/xiaomi/vayu/kernel-headers || exit 1

export TARGET_DISABLES_GMS=true
if [[ ${1:-} == --check-product ]]; then
    source build/envsetup.sh
    lunch aospa_vayu-cp2a-eng
    [[ $(get_build_var TARGET_PRODUCT) == aospa_vayu ]] &&
        [[ $(get_build_var TARGET_BUILD_VARIANT) == eng ]] &&
        [[ $(get_build_var TARGET_DISABLES_GMS) == true ]]
    exit "$?"
fi

exec ./rom-build.sh vayu --build-type eng --vanilla --module otapackage --jobs 24
