package tests

import "core:log"
import "core:strings"
import "core:testing"
import "../pcan"

// Needs no hardware.

@(test)
test_struct_layout :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(pcan.Msg), 16)
	testing.expect_value(t, offset_of(pcan.Msg, data), 6)
	testing.expect_value(t, size_of(pcan.Timestamp), 8)
}

@(test)
test_error_text :: proc(t: ^testing.T) {
	cases := [?]pcan.Status{pcan.OK, pcan.ERROR_QRCVEMPTY, pcan.ERROR_INITIALIZE, pcan.ERROR_ILLHW}
	for st in cases {
		buf: [256]u8
		res := pcan.GetErrorText(st, pcan.LANGUAGE_ENGLISH, &buf[0])
		text := string(cstring(&buf[0]))
		testing.expectf(t, res == pcan.OK, "GetErrorText(0x%x) = 0x%x", u32(st), u32(res))
		testing.expectf(t, len(text) > 0, "GetErrorText(0x%x) returned empty text", u32(st))
	}

	buf: [256]u8
	pcan.GetErrorText(pcan.OK, pcan.LANGUAGE_ENGLISH, &buf[0])
	testing.expect_value(t, string(cstring(&buf[0])), "No Error")
}

@(test)
test_api_version :: proc(t: ^testing.T) {
	buf: [256]u8
	st := pcan.GetValue(pcan.USB_BUS1, pcan.PARAMETER_API_VERSION, &buf[0], len(buf))
	if st != pcan.OK {
		skip("GetValue(API_VERSION) failed, cannot check version")
		return
	}
	version := string(cstring(&buf[0]))
	testing.expectf(t, strings.count(version, ".") == 3, "unexpected API version string %q", version)
}

@(test)
test_enumerate_channels :: proc(t: ^testing.T) {
	chans := available_channels()
	log.infof("available USB channels: %d", len(chans))
	for ch in chans {
		buf: [33]u8
		st := pcan.GetValue(ch, pcan.PARAMETER_HARDWARE_NAME, &buf[0], len(buf))
		testing.expectf(t, st == pcan.OK, "HARDWARE_NAME(%x) = 0x%x", u16(ch), u32(st))
		testing.expect_value(t, string(cstring(&buf[0])), "PCAN-USB")
	}
}

@(test)
test_hardware_info :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	device_id: u32
	st := pcan.GetValue(ch, pcan.PARAMETER_DEVICE_ID, &device_id, size_of(device_id))
	testing.expectf(t, st == pcan.OK, "DEVICE_ID = 0x%x", u32(st))

	controller: u8
	st = pcan.GetValue(ch, pcan.PARAMETER_CONTROLLER_NUMBER, &controller, size_of(controller))
	testing.expectf(t, st == pcan.OK, "CONTROLLER_NUMBER = 0x%x", u32(st))

	log.infof("device id %d, controller %d", device_id, controller)
}

@(test)
test_uninitialized_channel_errors :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	msg := std_msg(0x100, {1})
	ts: pcan.Timestamp
	testing.expect_value(t, pcan.Read(ch, &msg, &ts), pcan.ERROR_INITIALIZE)
	testing.expect_value(t, pcan.Write(ch, &msg), pcan.ERROR_INITIALIZE)
	testing.expect_value(t, pcan.Uninitialize(ch), pcan.ERROR_INITIALIZE)
}

@(test)
test_invalid_handle :: proc(t: ^testing.T) {
	testing.expect(t, pcan.Initialize(pcan.Handle(0), pcan.BAUD_500K) != pcan.OK, "Initialize(0) should fail")
	testing.expect(t, pcan.Initialize(pcan.Handle(0x5FF), pcan.BAUD_500K) != pcan.OK, "Initialize(unused handle) should fail")
}

@(test)
test_init_uninit_cycle :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	if !open_channel(t, ch) do return
	testing.expect_value(t, pcan.GetStatus(ch), pcan.OK)
	testing.expect_value(t, pcan.Uninitialize(ch), pcan.OK)
	testing.expect_value(t, pcan.Uninitialize(ch), pcan.ERROR_INITIALIZE)
}

@(test)
test_double_initialize :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)
	st := pcan.Initialize(ch, pcan.BAUD_500K)
	log.infof("second Initialize on open channel -> 0x%x", u32(st))
	testing.expectf(t, st != pcan.OK, "second Initialize on an open channel should not succeed")
}

// The driver accepts a zero baud register value without error; this records that behavior.
@(test)
test_zero_baudrate_behavior :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	st := pcan.Initialize(ch, pcan.Baudrate(0x0000))
	log.infof("Initialize(baud 0x0000) -> 0x%x", u32(st))
	if st == pcan.OK do pcan.Uninitialize(ch)
}

@(test)
test_all_baud_rates_initialize :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	bauds := [?]pcan.Baudrate{
		pcan.BAUD_1M, pcan.BAUD_800K, pcan.BAUD_500K, pcan.BAUD_250K, pcan.BAUD_125K,
		pcan.BAUD_100K, pcan.BAUD_95K, pcan.BAUD_83K, pcan.BAUD_50K, pcan.BAUD_47K,
		pcan.BAUD_33K, pcan.BAUD_20K, pcan.BAUD_10K, pcan.BAUD_5K,
	}
	for baud in bauds {
		st := pcan.Initialize(ch, baud)
		testing.expectf(t, st == pcan.OK, "Initialize(baud 0x%x) = 0x%x", u16(baud), u32(st))
		if st == pcan.OK do pcan.Uninitialize(ch)
	}
}

@(test)
test_busspeed_nominal_reported :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	if !open_channel(t, ch, pcan.BAUD_250K) do return
	defer pcan.Uninitialize(ch)
	speed: u32
	st := pcan.GetValue(ch, pcan.PARAMETER_BUSSPEED_NOMINAL, &speed, size_of(speed))
	testing.expectf(t, st == pcan.OK, "BUSSPEED_NOMINAL = 0x%x", u32(st))
	testing.expect_value(t, speed, 250_000)
}

@(test)
test_listen_only_roundtrip :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	original: u8
	st := pcan.GetValue(ch, pcan.PARAMETER_LISTEN_ONLY, &original, size_of(original))
	testing.expectf(t, st == pcan.OK, "GET LISTEN_ONLY = 0x%x", u32(st))
	defer pcan.SetValue(ch, pcan.PARAMETER_LISTEN_ONLY, &original, size_of(original))

	for want in ([2]u8{pcan.PARAMETER_ON, pcan.PARAMETER_OFF}) {
		v := want
		st = pcan.SetValue(ch, pcan.PARAMETER_LISTEN_ONLY, &v, size_of(v))
		testing.expectf(t, st == pcan.OK, "SET LISTEN_ONLY %d = 0x%x", want, u32(st))

		got: u8
		st = pcan.GetValue(ch, pcan.PARAMETER_LISTEN_ONLY, &got, size_of(got))
		testing.expect_value(t, st, pcan.OK)
		testing.expect_value(t, got, want)
	}
}

@(test)
test_filter_modes :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	testing.expect_value(t, pcan.FilterMessages(ch, 0, 0x7FF, pcan.MODE_STANDARD), pcan.OK)
	testing.expect_value(t, pcan.FilterMessages(ch, 0, 0x1FFFFFFF, pcan.MODE_EXTENDED), pcan.OK)

	for mode in ([2]u8{pcan.FILTER_OPEN, pcan.FILTER_CLOSE}) {
		v := mode
		testing.expectf(t, pcan.SetValue(ch, pcan.PARAMETER_MESSAGE_FILTER, &v, size_of(v)) == pcan.OK, "SET MESSAGE_FILTER %d", mode)
		got: u8
		testing.expect_value(t, pcan.GetValue(ch, pcan.PARAMETER_MESSAGE_FILTER, &got, size_of(got)), pcan.OK)
		testing.expect_value(t, got, mode)
	}
	open := pcan.FILTER_OPEN
	pcan.SetValue(ch, pcan.PARAMETER_MESSAGE_FILTER, &open, size_of(open))
}

@(test)
test_read_empty_queue :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	msg: pcan.Msg
	ts: pcan.Timestamp
	testing.expect_value(t, pcan.Read(ch, &msg, &ts), pcan.ERROR_QRCVEMPTY)
}

first_device :: proc() -> (pcan.Handle, bool) {
	chans := available_channels()
	if len(chans) == 0 {
		return 0, false
	}
	return chans[0], true
}

// Records the capability flags the driver reports. The API exposes no internal loopback or self-test mode.
@(test)
test_channel_features :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	features: u32
	st := pcan.GetValue(ch, pcan.PARAMETER_CHANNEL_FEATURES, &features, size_of(features))
	testing.expect_value(t, st, pcan.OK)
	log.infof("channel features 0x%x (fd=%v delay=%v io=%v xl=%v)", features,
		features & 0x01 != 0, features & 0x02 != 0, features & 0x04 != 0, features & 0x08 != 0)
}
