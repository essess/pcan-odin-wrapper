package tests

import "core:fmt"
import "core:log"
import "core:strings"
import "core:testing"
import "../pcan"

// Single-device tests for identification, lookup, and the acceptance filter parameters.

@(test)
test_lookup_channel :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	found: pcan.Handle
	testing.expect_value(t, pcan.LookUpChannel("devicetype=pcan_usb", &found), pcan.OK)
	chans := available_channels()
	present := false
	for c in chans do if c == found do present = true
	testing.expectf(t, present, "lookup returned handle 0x%x, not an available channel", u16(found))

	// A lookup with no match leaves the handle untouched rather than failing.
	found = 0
	pcan.LookUpChannel("devicetype=pcan_pci", &found)
	testing.expectf(t, found == 0, "PCI lookup set handle 0x%x", u16(found))
	testing.expect_value(t, pcan.LookUpChannel("devicetype=pcan_usb,unknownparam=4", &found), pcan.OK)

	dev: u32
	pcan.GetValue(ch, pcan.PARAMETER_DEVICE_ID, &dev, size_of(dev))
	query := strings.clone_to_cstring(fmt.tprintf("devicetype=pcan_usb,deviceid=%d", dev), context.temp_allocator)
	testing.expect_value(t, pcan.LookUpChannel(query, &found), pcan.OK)
}

@(test)
test_device_identity_strings :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}

	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	fw: [32]u8
	st := pcan.GetValue(ch, pcan.PARAMETER_FIRMWARE_VERSION, &fw[0], len(fw))
	testing.expect_value(t, st, pcan.OK)
	version := string(cstring(&fw[0]))
	testing.expectf(t, strings.count(version, ".") == 2, "firmware version %q", version)

	pn: [32]u8
	st = pcan.GetValue(ch, pcan.PARAMETER_DEVICE_PART_NUMBER, &pn[0], len(pn))
	testing.expect_value(t, st, pcan.OK)
	part := string(cstring(&pn[0]))
	testing.expectf(t, strings.has_prefix(part, "IPEH-"), "part number %q", part)

	guid: [64]u8
	st = pcan.GetValue(ch, pcan.PARAMETER_DEVICE_GUID, &guid[0], len(guid))
	if st == pcan.ERROR_ILLPARAMTYPE {
		skip("DEVICE_GUID needs an FPGA-based PCAN-USB FD device; this adapter does not support it")
		return
	}
	testing.expect_value(t, st, pcan.OK)
	id := string(cstring(&guid[0]))
	testing.expectf(t, len(id) == 36 && id[8] == '-' && id[13] == '-' && id[18] == '-' && id[23] == '-', "GUID %q", id)
	log.infof("firmware %s, part %s, guid %s", version, part, id)
}

@(test)
test_hard_reset_status_roundtrip :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	for on in ([2]bool{true, false}) {
		set_flag(t, ch, pcan.PARAMETER_HARD_RESET_STATUS, on)
		v: u8
		testing.expect_value(t, pcan.GetValue(ch, pcan.PARAMETER_HARD_RESET_STATUS, &v, size_of(v)), pcan.OK)
		testing.expect_value(t, v, pcan.PARAMETER_ON if on else pcan.PARAMETER_OFF)
	}
}

@(test)
test_channel_identifying_roundtrip :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	for on in ([2]bool{true, false}) {
		set_flag(t, ch, pcan.PARAMETER_CHANNEL_IDENTIFYING, on)
		v: u8
		testing.expect_value(t, pcan.GetValue(ch, pcan.PARAMETER_CHANNEL_IDENTIFYING, &v, size_of(v)), pcan.OK)
		testing.expect_value(t, v, pcan.PARAMETER_ON if on else pcan.PARAMETER_OFF)
	}
}

@(test)
test_bitrate_info_btr_matches_initialized_rate :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	if !open_channel(t, ch, pcan.BAUD_250K) do return
	defer pcan.Uninitialize(ch)

	btr: u16
	testing.expect_value(t, pcan.GetValue(ch, pcan.PARAMETER_BITRATE_INFO_BTR, &btr, size_of(btr)), pcan.OK)
	testing.expectf(t, btr == u16(pcan.BAUD_250K), "BITRATE_INFO_BTR 0x%x, expected 0x%x", btr, u16(pcan.BAUD_250K))
}

@(test)
test_bitrate_adapting_roundtrip :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	// Bit-rate adapting only takes effect at Initialize time, so set it on a closed channel.
	for on in ([2]bool{true, false}) {
		set_flag(t, ch, pcan.PARAMETER_BITRATE_ADAPTING, on)
		v: u8
		testing.expect_value(t, pcan.GetValue(ch, pcan.PARAMETER_BITRATE_ADAPTING, &v, size_of(v)), pcan.OK)
		testing.expect_value(t, v, pcan.PARAMETER_ON if on else pcan.PARAMETER_OFF)
	}
	set_flag(t, ch, pcan.PARAMETER_BITRATE_ADAPTING, false)
}

// Filter value: acceptance code in the upper 4 bytes, mask in the lower 4.
@(private = "file")
acceptance_roundtrip :: proc(t: ^testing.T, ch: pcan.Handle, param: pcan.Parameter) {
	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	original: u64
	testing.expect_value(t, pcan.GetValue(ch, param, &original, size_of(original)), pcan.OK)
	defer pcan.SetValue(ch, param, &original, size_of(original))

	want: u64 = 0x0000_0123_0000_07F8
	testing.expect_value(t, pcan.SetValue(ch, param, &want, size_of(want)), pcan.OK)
	got: u64
	testing.expect_value(t, pcan.GetValue(ch, param, &got, size_of(got)), pcan.OK)
	testing.expectf(t, got == want, "acceptance filter read back 0x%x, want 0x%x", got, want)
}

@(test)
test_acceptance_filter_11bit :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	acceptance_roundtrip(t, ch, pcan.PARAMETER_ACCEPTANCE_FILTER_11BIT)
}

@(test)
test_acceptance_filter_29bit :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	acceptance_roundtrip(t, ch, pcan.PARAMETER_ACCEPTANCE_FILTER_29BIT)
}
