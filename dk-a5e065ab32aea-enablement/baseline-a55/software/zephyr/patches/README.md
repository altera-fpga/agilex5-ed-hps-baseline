# Patches

Optional source patches. `patches/zephyr/*.patch` is applied to
`../zephyrproject/zephyr`. `patches/atf/*.patch` is applied to
`../bootloader/tf-a`. Both directories start empty. A directory with no
`.patch` files is skipped.

Files are applied in file-name order. Name them `NNNN-<component>-<summary>.patch` with a zero-padded number.

## Example

```bash
git format-patch -1 --stdout HEAD > patches/zephyr/0010-zephyr-<summary>.patch
```

Run that from the Zephyr or TF-A git checkout, and write the file into the matching directory here.

See [Add a patch to Zephyr or ATF](../README.md#add-a-patch-to-zephyr-or-atf).
