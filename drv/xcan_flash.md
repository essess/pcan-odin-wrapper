# xcan_flash.bin

A 128 KB dump of the internal flash of an XCAN-USB adapter (STM32, DFU device `0483:df11`), read over DFU from `0x08000000` to `0x08020000`.

- MD5: `19460ab38ea5f889dd7624fefc43f0af`
- Contents: the device's DFU bootloader (about 15 KB, vector table at `0x08000000`), the rest blank (`0xFF`). It is **not** the PCAN application firmware.
- Option bytes are not included.

## Tools

`dfu-util` on Linux (tested with 0.11). The adapter must enumerate as `[0483:df11]` (`lsusb` shows "STM Device in DFU Mode"). Check with:

```
dfu-util -l
```

## Inspect

Read the flash back to a file, without modifying the device:

```
dfu-util -a 0 -s 0x08000000:0x20000 -U readback.bin
md5sum readback.bin
```

## Write

This erases the device's flash and replaces it. Back up first with the command above unless you have a copy.

```
dfu-util -a 0 -s 0x08000000:0x20000 -D xcan_flash.bin
```

Add `:leave` after the range to reboot the device out of DFU when the write finishes:

```
dfu-util -a 0 -s 0x08000000:0x20000:leave -D xcan_flash.bin
```

Then verify:

```
dfu-util -a 0 -s 0x08000000:0x20000 -U verify.bin
md5sum verify.bin
```

## Cautions

- The image is a bootloader only. A device flashed with it won't run an application until real firmware is written.
- The bootloader may be specific to this hardware. Writing it to a different board can leave it unusable without SWD recovery.
- Option bytes (including read protection) are untouched by the commands above. Don't write them unless you mean to.
