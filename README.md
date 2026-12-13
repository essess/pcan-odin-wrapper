# pcan

An [Odin](https://odin-lang.org/) wrapper for the PEAK PCAN-Basic API, for PCAN-USB adapters on Windows.

The package is a thin binding over `PCANBasic.dll`. Procedure names follow the C API without the `CAN_` prefix, so `CAN_Initialize` is `pcan.Initialize`.

## Using the package

This repository is meant to be used as a git submodule. Import the `pcan` directory from your Odin code:

```odin
import "pcan"

main :: proc() {
	if pcan.Initialize(pcan.USB_BUS1, pcan.BAUD_500K) != pcan.OK do return
	defer pcan.Uninitialize(pcan.USB_BUS1)

	tx := pcan.Msg{id = 0x123, msgtype = pcan.MESSAGE_STANDARD, len = 2, data = {0xDE, 0xAD, 0, 0, 0, 0, 0, 0}}
	pcan.Write(pcan.USB_BUS1, &tx)

	rx: pcan.Msg
	ts: pcan.Timestamp
	if pcan.Read(pcan.USB_BUS1, &rx, &ts) == pcan.OK {
		// rx.id, rx.data[:rx.len]
	}
}
```

`Read` returns `pcan.ERROR_QRCVEMPTY` when no frame is waiting. Check for that rather than treating it as a failure.

### Receiving with a callback

Instead of polling `Read`, `start_receiver` runs a thread that waits on a Windows event. The driver signals the event when a frame arrives, and the thread calls your procedure for each frame:

```odin
import "core:fmt"
import "pcan"

on_frame :: proc(msg: pcan.Msg, ts: pcan.Timestamp, user: rawptr) {
	data := msg.data
	fmt.printfln("id=0x%x len=%d data=%v", msg.id, msg.len, data[:msg.len])
}

main :: proc() {
	if pcan.Initialize(pcan.USB_BUS1, pcan.BAUD_500K) != pcan.OK do return
	defer pcan.Uninitialize(pcan.USB_BUS1)

	r, st := pcan.start_receiver(pcan.USB_BUS1, on_frame)
	if st != pcan.OK do return
	defer pcan.stop_receiver(r)

	// Transmit, wait, or do other work while frames arrive.
}
```

The callback runs on the receiver's thread. Don't call `Uninitialize` or `stop_receiver` from inside it. Stop the receiver before you uninitialize the channel; the `defer`s above do that in the right order.

### Examples in the tests

The test suite doubles as worked examples. These are the most useful starting points:

- [`tests/receive_test.odin`](tests/receive_test.odin): the callback receiver, including delivery of 50 frames in order and clean stop.
- [`tests/loopback_test.odin`](tests/loopback_test.odin): sending and receiving standard and extended frames, DLC and ID edge cases, filters, bitrates, and a batched stress run.
- [`tests/bus_test.odin`](tests/bus_test.odin): transmit echoes, flooding the transmit queue, and reset.
- [`tests/identity_test.odin`](tests/identity_test.odin): device identity, channel lookup, and acceptance filters.

[tests/README.md](tests/README.md) lists every test and what it checks.

### Runtime requirements

Either of these works:

- **Driver setup (system install):** install PEAK's Device Driver Setup, which puts `PCANBasic.dll` on the normal system path. Download it from [peak-system.com/quick/DrvSetup](https://www.peak-system.com/quick/DrvSetup).
- **Vendored DLL:** the DLLs in `pcan/lib/` can be used directly. Place the matching one next to your exe. For x86 apps on x64 Windows, use the x86 DLL.

ARM64 applications need the ARM64 DLL in the application folder, next to the exe.

## What is included

- `pcan/pcan.odin`: the bindings: types, status codes, baud rates, message flags, parameters, and the foreign procedures.
- `pcan/lib/x64`, `pcan/lib/x86`, `pcan/lib/arm64`: the import library and DLL for each architecture. The SDK ships only import libraries, not static ones.
- `tests/`: the test suite. See [tests/README.md](tests/README.md).

## Support

| Architecture | Status |
|---|---|
| x64 | Tested on Windows 11 with a PCAN-USB adapter |
| x86 | Tested on Windows 11 |
| ARM64 | Best effort. Not tested |

The bindings cover classic CAN on PCAN-USB. CAN FD and CAN XL calls, and the I/O parameters, aren't bound, since the adapter doesn't support them. The SDK documents only the features the adapter reports.

## Testing

See [tests/README.md](tests/README.md) for how to run the suite, what each test checks, and which tests need one or two adapters.

## License

Copyright (c) 2026 Sean Stasiak. The wrapper code is licensed under the BSD 3-Clause License with Attribution. See [LICENSE](LICENSE).

Attribution: [`pcan`](https://github.com/essess/pcan-odin-wrapper) by Sean Stasiak.

The PEAK files in `drv/` and `pcan/lib/` (`PCANBasic.dll`, the import libraries, and the SDK) are not covered by this license. They remain under PEAK-System's license terms, which are in the SDK ReadMe.
