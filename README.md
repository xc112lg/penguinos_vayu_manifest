# PenguinOS for vayu

This manifest brings up PenguinOS Celerity for the POCO X3 Pro (`vayu`). It uses the original `derp17` vendor and kernel projects, the PenguinOS device tree, and a local patch series for the ROM and Qualcomm projects.

Both repositories are private. Authenticate Git with an account that can read them before syncing.

```sh
mkdir penguinos-vayu
cd penguinos-vayu
gh auth setup-git
repo init -u https://github.com/Project-PenguinOS/manifest.git -b celerity --git-lfs --depth=1
git clone --branch celerity https://github.com/xc112lg/penguinos_vayu_manifest.git .repo/local_manifests
repo sync -c -j40 --force-sync --no-clone-bundle --no-tags --prune --optimized-fetch
bash .repo/local_manifests/build-vayu.sh
```

The build helper applies the local patches, loads the RBE setup referenced by the original blossom build, exports the Qualcomm kernel headers, and runs `./rom-build.sh vayu --build-type eng --vanilla --module otapackage --jobs 24`. The OTA is written under `out/target/product/vayu/` if packaging succeeds.

The PenguinOS manifest used to prepare this checkout was at commit `0f475831881a4ecf0b451ac96fd0477c1d8fd30a`. The third field in `patches/series.tsv` records each patched project's base commit. Run `build-vayu.sh --prepare-only` to apply the patches and install the support files without configuring RBE or building.
