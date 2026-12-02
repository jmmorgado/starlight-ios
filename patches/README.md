# Patches to moonlight-common-c

The `moonlight-common/moonlight-common-c` submodule points at the upstream Moonlight project, unchanged.
The build workflows apply every `.patch` here on top of it, in name order, before building.

- `0001-rubylight-control-messages.patch`: reads the `a=x-rl-control` lines of the host's RTSP DESCRIBE
  answer, lets the app send Rubylight's control messages (`0x5530`–`0x55FF`) on the encrypted control
  stream, and hands the ones the host sends to the app (`LiSetRubylightControlListener`). With any other
  host nothing changes. Used for the keyboard that follows the PC's text fields (`0x553B`) and the
  device-drawn cursor (`0x5540`–`0x5542`).

## Updating moonlight-common-c

1. Move the submodule to the new upstream commit.
2. Run `git -C moonlight-common/moonlight-common-c apply --check ../../patches/moonlight-common-c/*.patch`.
3. If a patch no longer applies, apply it by hand in the submodule, then regenerate it with
   `git -C moonlight-common/moonlight-common-c diff > patches/moonlight-common-c/<name>.patch`.

A patch that doesn't apply fails the build before anything reaches a release.
