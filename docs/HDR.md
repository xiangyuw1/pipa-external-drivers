# Pipa HDR integration

This repository owns the [V4L2 Codec2 implementation](../v4l2_codec2/) and
its [standalone build](../v4l2_codec2/standalone/README.md). The kernel and
the optional deployment repository are separate. Neither a kernel build nor
a Codec2 build installs a module on the tablet.

## Native integration

- Venus must expose the supported HEVC profiles through V4L2. Codec2 registers
  static HDR information only for non-secure HEVC Main 10. Read SPS/VUI and
  prefix SEI from the merged access unit, retaining the Venus CSD workaround.
  See the [decoder checklist](../v4l2_codec2/HDR10-TODO.md).
- The kernel supplies the DSI EDID, connector properties and plane ColorOps.
  Declaring the plane chain satisfies this ROM's Composer checks; it does not
  implement hardware LUT or matrix updates. Review that separately.
- The tested ROM exposes HDR input types 2 and 3 but produces washed-out
  video with PQ output. Omitting output mode 11 while keeping HLG and HDR
  input capabilities yielded `NATIVE / DISPLAY_P3` on the tested clip.
  The current workaround affects all EDID-backed displays. A native Composer
  change should target the affected panel and be tested with external outputs.
  There is no corresponding vendor Composer source in this checkout.

## Deployment moved to pipa-hdr

Check out `pipa-hdr` alongside the kernel, not under `external-drivers`.
The deployment layout starts at `pipa-hdr` commit `a552ced`. From that
repository run `./build.sh --full` with the original Composer ELF and the
standalone decoder in `out-pipa/codec-build`. Set `PIPA_OUT` and `BUILD_DIR`
to absolute paths for other layouts. The output is `pipa-hdr/dist/`.

| Former path here | Path in `pipa-hdr` |
| --- | --- |
| `hdr-gpu/` | `modules/composer-codec2/` and `compatibility/gpu-fallback/` |
| `composer-mode11/` | `compatibility/composer-patch/` |
| `composer-negotiation/` | `tests/composer-profile/` |
| `v4l2_codec2/standalone/trial*.sh`, `Profiles.java` | `tools/trial/codec2/` |

Brightness configuration lives in `pipa-hdr/modules/brightness/`. MP4
extractor compatibility remains independent in `pipa-video`. Do not add
ROM binaries, build caches or deployment ZIPs to this source tree.
