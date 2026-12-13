# PCAN-USB wrapper tests

## How to run

### Requirements

- Windows 10 or 11 (x64 for the main run; x86 also tested).
- [Odin](https://odin-lang.org/). Tested with `dev-2026-12-nightly`.
- PEAK's Device Driver Setup, which installs the driver and `PCANBasic.dll`. Without it, the copy steps below place the DLL next to the test exe. The DLLs ship in `drv/PCAN-Basic.zip`, already copied to `pcan/lib/x64/` and `pcan/lib/x86/`.
- Hardware:
  - **One PCAN-USB** runs the single-device tests.
  - **Two PCAN-USB adapters, wired to each other on one bus** (CAN_H to CAN_H, CAN_L to CAN_L, with termination), run the two-device tests. Without the wiring, those tests skip with a reason.
- Close PCAN-View and any other program using the adapters. Only one process can open a channel at a time.

### Commands

The `copy` lines are only needed when PEAK's Device Driver Setup isn't installed. Run from the repository root. The tests use hardware, so run them one at a time:

```
mkdir build
copy pcan\lib\x64\PCANBasic.dll build\
odin test tests -define:ODIN_TEST_THREADS=1 -out:build\tests.exe
```

`odin test` builds the test binary, runs it, and prints the results. Keep `ODIN_TEST_THREADS=1`, or tests will run in parallel and fight over the adapters.

For x86, use `-target:windows_i386` and the x86 DLL:

```
mkdir build_x86
copy pcan\lib\x86\PCANBasic.dll build_x86\
odin test tests -target:windows_i386 -define:ODIN_TEST_THREADS=1 -out:build_x86\tests.exe
```

To run one test, add `-define:ODIN_TEST_NAMES=tests.test_name`.

Run time: the full suite takes about 70 seconds with the two adapters looped together. The two-device tests take about 32 seconds of that (23 tests, including the diagnostic probe). Most of that time is the 500-frame stress test and the 200-frame FIFO test.

Odin counts a skipped test as a pass. The `SKIP:` lines in the log are the only sign that a test didn't run, so check them.

Smoke test (a manual check, not part of `odin test`):

```
odin build tests\smoke -out:build\smoke.exe
copy pcan\lib\x64\PCANBasic.dll build\
build\smoke.exe
```

## Test summary

**Devices** column: `none` = no adapter needed, `1` = one adapter, `2` = two adapters looped together (see [loopback](#loopback-detection)).

Rows link to the in-depth notes at the end of this document.

### API (`api_test.odin`)

| Test | Devices | What it does | Notes |
|---|---|---|---|
| `test_struct_layout` | none | Checks `Msg` is 16 bytes with data at offset 6, and `Timestamp` is 8 bytes. | [api](#api-tests) |
| `test_error_text` | none | `GetErrorText` returns English text for OK, QRCVEMPTY, INITIALIZE, and ILLHW. | [api](#api-tests) |
| `test_api_version` | 1 | API version string has the `a.b.c.d` form. | [api](#api-tests) |
| `test_enumerate_channels` | 1+ | Lists available USB channels; each reports `PCAN-USB`. | [api](#api-tests) |
| `test_hardware_info` | 1 | `DEVICE_ID` and `CONTROLLER_NUMBER` read back. | [api](#api-tests) |
| `test_uninitialized_channel_errors` | 1 | Read, Write, and Uninitialize on a closed channel return `ERROR_INITIALIZE`. | [api](#api-tests) |
| `test_invalid_handle` | none | Initialize on handle 0 and an unused handle fails. | [api](#api-tests) |
| `test_init_uninit_cycle` | 1 | Initialize, `GetStatus` OK, Uninitialize, then a second Uninitialize errors. | [api](#api-tests) |
| `test_double_initialize` | 1 | A second Initialize on an open channel returns non-OK. | [api](#api-tests) |
| `test_zero_baudrate_behavior` | 1 | Logs the result of Initialize with baud `0x0000`. Doesn't assert. | [api](#api-tests) |
| `test_all_baud_rates_initialize` | 1 | All 14 baud-rate constants initialize. | [api](#api-tests) |
| `test_busspeed_nominal_reported` | 1 | `BUSSPEED_NOMINAL` reads 250000 after opening at 250K. | [api](#api-tests) |
| `test_listen_only_roundtrip` | 1 | `LISTEN_ONLY` set to ON and OFF, read back each time. | [api](#api-tests) |
| `test_filter_modes` | 1 | Standard and extended range filters are accepted; `MESSAGE_FILTER` round-trips OPEN and CLOSE. | [api](#api-tests) |
| `test_read_empty_queue` | 1 | Read on an empty queue returns `ERROR_QRCVEMPTY`. | [api](#api-tests) |
| `test_channel_features` | 1 | Logs the feature flags. This adapter reports `0x0`. | [api](#api-tests) |

### Transmit, echo, and status (`bus_test.odin`)

| Test | Devices | What it does | Notes |
|---|---|---|---|
| `test_echo_off_then_on` | 2 | No echo with echo off; one echo with echo on. | [echo](#echo-tests) |
| `test_echo_standard_content` | 2 | An echoed standard frame has the same ID, length, and data, with the echo flag set. | [echo](#echo-tests) |
| `test_echo_extended_and_rtr` | 2 | Extended and RTR frames are echoed with the right type. | [echo](#echo-tests) |
| `test_echo_dlc_and_id_boundaries` | 2 | DLC 0 to 8 and the ID limits echo correctly. | [echo](#echo-tests) |
| `test_echo_fifo_and_timestamps` | 2 | 200 echoes arrive in order with non-decreasing timestamps. | [echo](#echo-tests) |
| `test_echo_each_bitrate` | 2 | Echoes arrive at 1M, 500K, 250K, 125K, and 50K. | [echo](#echo-tests) |
| `test_unacked_tx_reports_no_bus_error` | 1 | 40 frames with no acknowledger produce no error or status frames, and `GetStatus` stays clean. | [bus errors](#bus-error-tests) |
| `test_transmit_flood_status_codes` | 1 | 20000 Writes return only OK or XMTFULL, and the queue drains afterwards. | [bus errors](#bus-error-tests) |
| `test_reset_clears_echo_queue` | 1 | `Reset` discards pending frames. | [bus errors](#bus-error-tests) |
| `test_receive_flags_roundtrip` | 1 | Error, status, echo, and RECEIVE_STATUS flags round-trip. | [api](#api-tests) |
| `test_busoff_autoreset_roundtrip` | 1 | `BUSOFF_AUTORESET` round-trips. | [api](#api-tests) |

### Identity, lookup, and acceptance filters (`identity_test.odin`)

| Test | Devices | What it does | Notes |
|---|---|---|---|
| `test_lookup_channel` | 1 | `LookUpChannel` finds the USB device by type and ID, and leaves the handle untouched for PCI. | [identity](#identity-tests) |
| `test_device_identity_strings` | 1 | Firmware version (`a.b.c`), part number (`IPEH-…`), and GUID format. Skips the GUID on this adapter. | [identity](#identity-tests) |
| `test_hard_reset_status_roundtrip` | 1 | `HARD_RESET_STATUS` round-trips. | [identity](#identity-tests) |
| `test_channel_identifying_roundtrip` | 1 | Identify LED turns on and off. | [identity](#identity-tests) |
| `test_bitrate_info_btr_matches_initialized_rate` | 1 | `BITRATE_INFO_BTR` equals the 250K register value after opening at 250K. | [identity](#identity-tests) |
| `test_bitrate_adapting_roundtrip` | 1 | `BITRATE_ADAPTING` round-trips on a closed channel. | [identity](#identity-tests) |
| `test_acceptance_filter_11bit` | 1 | 11-bit code and mask round-trip, then the original value is restored. | [identity](#identity-tests) |
| `test_acceptance_filter_29bit` | 1 | 29-bit code and mask round-trip, then the original value is restored. | [identity](#identity-tests) |

### Loopback data path (`loopback_test.odin`)

All need `2` devices.

| Test | What it does | Notes |
|---|---|---|
| `test_loopback_standard_both_ways` | A to B and B to A, standard frame, ID and data match. | [loopback](#loopback-tests) |
| `test_loopback_extended_frames` | Extended frame with 8 data bytes. | [loopback](#loopback-tests) |
| `test_loopback_id_boundaries` | IDs 0x000 and 0x7FF (standard), 0 and 0x1FFFFFFF (extended). | [loopback](#loopback-tests) |
| `test_loopback_dlc_range` | DLC 0 to 8. | [loopback](#loopback-tests) |
| `test_loopback_rtr_frame` | RTR frame is received as RTR. | [loopback](#loopback-tests) |
| `test_loopback_fifo_order_and_count` | 200 frames arrive, in order. | [loopback](#loopback-tests) |
| `test_loopback_timestamps_monotonic` | 20 receive timestamps strictly increase. | [loopback](#loopback-tests) |
| `test_loopback_filter_custom_range` | Standard range filter passes only its IDs; a second call widens it. | [loopback](#loopback-tests) |
| `test_loopback_filter_extended_range` | Extended range filter passes only IDs inside it. | [loopback](#loopback-tests) |
| `test_loopback_filter_closed` | Closed filter delivers nothing. | [loopback](#loopback-tests) |
| `test_loopback_bitrates` | Round trip at 1M, 500K, 250K, and 125K. | [loopback](#loopback-tests) |
| `test_loopback_listen_only_does_not_ack` | A listen-only node doesn't acknowledge, so nothing is delivered. | [loopback](#loopback-tests) |
| `test_loopback_reset_flushes_queue` | `Reset` on the receiver empties its queue. | [loopback](#loopback-tests) |
| `test_loopback_status_after_traffic` | `GetStatus` stays OK after traffic. | [loopback](#loopback-tests) |
| `test_loopback_stress_both_ways` | 500 frames each way, in batches of 50, all delivered. | [loopback](#loopback-tests) |

### Loopback transmit, echo, and errors (`loopback_bus_test.odin`)

| Test | Devices | What it does | Notes |
|---|---|---|---|
| `test_loopback_unacked_tx_raises_bus_errors` | 2 | **Skipped.** Expects bus errors from an unacknowledged transmit. | [bus errors](#bus-error-tests) |
| `test_loopback_bus_off_then_manual_reset` | 2 | **Skipped.** Expects bus-off, then recovery after `Reset`. | [bus errors](#bus-error-tests) |
| `test_loopback_busoff_autoreset_recovers` | 2 | **Skipped.** Expects bus-off, then automatic recovery. | [bus errors](#bus-error-tests) |
| `test_loopback_bitrate_mismatch_error_frames` | 2 | **Skipped.** Expects error frames from a 500K to 250K mismatch. | [bus errors](#bus-error-tests) |
| `test_loopback_error_frames_suppressed_when_off` | 2 | With error frames off, none reach the receiver. | [bus errors](#bus-error-tests) |
| `test_loopback_echo_matches_acknowledged_frames` | 2 | 30 transmits give 30 echoes and 30 deliveries. | [echo](#echo-tests) |
| `test_loopback_receive_status_gates_echo_not_data` | 2 | With RECEIVE_STATUS off, echoes stop but data still arrives. | [echo](#echo-tests) |

### Event-driven receiver (`receive_test.odin`)

| Test | Devices | What it does | Notes |
|---|---|---|---|
| `test_receive_callback_delivers_frames` | 2 | 50 frames sent to a callback receiver arrive in order with the right payloads. | [receiver](#event-driven-receiver) |
| `test_receive_stop_is_prompt` | 1 | `stop_receiver` returns within a second, and no callback fires. | [receiver](#event-driven-receiver) |
| `test_receive_silent_after_stop` | 2 | After `stop_receiver`, frames sent to the channel don't reach the callback. | [receiver](#event-driven-receiver) |

### Diagnostic (`probe_bus_test.odin`)

| Test | Devices | What it does | Notes |
|---|---|---|---|
| `test_probe_bus_scenarios` | 2 | Logs echo, data, error, and status counts for four bus setups. No assertions. | [diagnostic](#diagnostic-probe) |

## In-depth notes

### Loopback detection

`loopback_pair()` (in `helpers.odin`) finds two available channels, opens both at 500K, and sends one probe frame from the first to the second. If the second receives it, the two devices are on the same bus, and the test runs. The probe retries three times because the contact is intermittent. If it fails, the test logs `SKIP: two devices present but not looped back to each other` and returns.

Tests that need a second device use `loopback_pair()`. The echo tests keep the partner device open during the test, so it can acknowledge frames.

### API tests

These check the bindings and parameter behavior. Most don't need traffic on the bus. Two behaviors to know:

- `Initialize` with baud `0x0000` succeeds. `test_zero_baudrate_behavior` only logs it.
- A second `Initialize` on an open channel returns `0x4000000`.

### Echo tests

A transmit echo (`MESSAGE_ECHO`, enabled by `PARAMETER_ALLOW_ECHO_FRAMES`) is the adapter's record of a frame it sent.

- With a second device acknowledging, every transmit is echoed.
- On an empty bus, a channel echoes its first one or two frames and then none. Reset and an idle period don't restore echoes. So the echo tests need a partner on the bus.
- Echo is not proof of acknowledgment. With a listen-only partner or a bitrate mismatch, all 30 echoes still arrive, but the partner receives no data. See the diagnostic below.

### Bus-error tests

The tests that expect bus errors, bus-off, or error frames are currently skipped. `BUS_ERROR_TESTS_SKIPPED` in `loopback_bus_test.odin` controls this. Set it to `false` to run them.

Why they're skipped: the adapter reports no bus errors, no error frames, and no bus-off in any setup we tried, including:

- a listen-only receiver, which can't acknowledge, so a transmit should produce ACK errors;
- a 500K transmitter and a 250K receiver, which should produce bit or form errors;
- an unacknowledged transmit.

The API has no way to read the controller's error counters directly, so there's no way to tell whether the adapter counts these errors and the driver fails to report them, or the adapter doesn't count them.

The tests in `bus_test.odin` that run on one device (`test_unacked_tx_reports_no_bus_error`, `test_transmit_flood_status_codes`, `test_reset_clears_echo_queue`) only assert what the adapter does report: no error frames, clean status, flood status codes, and queue reset.

### Loopback tests

`loopback_test.odin` covers the data path between two devices. These passed on every run with the wiring connected. Two behaviors matter for the design:

- Filters persist across Initialize and Uninitialize. `open_channel` resets them to fully open, so each test starts clean.
- `CAN_FilterMessages` takes a message type (`MODE_STANDARD` or `MODE_EXTENDED`), not a filter state, and each call adds a range.
- A listen-only node doesn't acknowledge. With no other node to acknowledge a frame, the listen-only receiver gets nothing. That's correct CAN behavior.
- Sending 500 frames without reading first drops frames at the receiver, so the stress test reads in batches.

### Identity tests

- `FIRMWARE_VERSION` needs an initialized channel.
- `DEVICE_GUID` returns `ILLPARAMTYPE` (0x4000) on this adapter. The GUID test skips with that reason. The parameter documentation says it needs an FPGA-based FD device.
- `5VOLTS_POWER` needs the PCAN-USB Hub. It's bound but not tested.
- `BITRATE_ADAPTING` takes effect only at Initialize time, so the test sets it on a closed channel.
- The acceptance-filter values are 64-bit: the 32-bit code in the upper half, the mask in the lower half. Each test restores the original value.

### Event-driven receiver

`start_receiver` creates a Windows event and passes it to the driver with `PARAMETER_RECEIVE_EVENT`. A thread waits on the event (with a 100 ms timeout, so a stop request is noticed promptly), drains the receive queue with `Read` until it's empty, and calls the callback for each frame. `stop_receiver` sets a stop flag, signals the event, joins the thread, detaches the event from the channel, and closes the handle.

Callbacks run on the receiver thread. The tests check that every frame arrives, in order, and that nothing arrives after stop.

### Diagnostic probe

`test_probe_bus_scenarios` runs four setups and logs what each side reports:

| Setup | Echoes at A | Data at B | Errors or status |
|---|---|---|---|
| Both normal, 500K | 30 | 30 | none |
| B listen-only | 30 | 0 | none |
| B at 250K (mismatch) | 30 | 0 | none |
| Both normal again | 30 | 30 | none |

It has no assertions. It exists to record that echoes don't prove acknowledgment and that no error reporting appears. Run it when investigating bus behavior.
