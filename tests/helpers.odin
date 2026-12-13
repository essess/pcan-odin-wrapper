package tests

import "core:log"
import "core:testing"
import "core:time"
import "../pcan"

Frame :: struct {
	msg: pcan.Msg,
	ts:  pcan.Timestamp,
}

POLL_INTERVAL :: 200 * time.Microsecond

skip :: proc(reason: string) {
	log.warnf("SKIP: %s", reason)
}

channel_condition :: proc(ch: pcan.Handle) -> (cond: u32, st: pcan.Status) {
	st = pcan.GetValue(ch, pcan.PARAMETER_CHANNEL_CONDITION, &cond, size_of(cond))
	return
}

// All USB channels that the driver reports as available (plugged in and not in use).
available_channels :: proc(allocator := context.temp_allocator) -> []pcan.Handle {
	all := [?]pcan.Handle{
		pcan.USB_BUS1,  pcan.USB_BUS2,  pcan.USB_BUS3,  pcan.USB_BUS4,
		pcan.USB_BUS5,  pcan.USB_BUS6,  pcan.USB_BUS7,  pcan.USB_BUS8,
		pcan.USB_BUS9,  pcan.USB_BUS10, pcan.USB_BUS11, pcan.USB_BUS12,
		pcan.USB_BUS13, pcan.USB_BUS14, pcan.USB_BUS15, pcan.USB_BUS16,
	}
	found := make([dynamic]pcan.Handle, allocator)
	for ch in all {
		cond, st := channel_condition(ch)
		if st == pcan.OK && cond & pcan.CHANNEL_AVAILABLE != 0 {
			append(&found, ch)
		}
	}
	return found[:]
}

// Returns the first two available channels, or ok=false when fewer than two devices are present.
two_devices :: proc() -> (a, b: pcan.Handle, ok: bool) {
	chans := available_channels()
	if len(chans) < 2 {
		return
	}
	return chans[0], chans[1], true
}

// Sends one frame from a to b and checks it arrives. Opens and closes both channels.
// Returns true only when the bus actually connects the two devices.
probe_loopback :: proc(a, b: pcan.Handle) -> bool {
	if pcan.Initialize(a, pcan.BAUD_500K) != pcan.OK do return false
	defer pcan.Uninitialize(a)
	if pcan.Initialize(b, pcan.BAUD_500K) != pcan.OK do return false
	defer pcan.Uninitialize(b)

	probe := pcan.Msg{id = 0x7A1, msgtype = pcan.MESSAGE_STANDARD, len = 2, data = {0xDE, 0xAD, 0, 0, 0, 0, 0, 0}}
	if pcan.Write(a, &probe) != pcan.OK do return false

	frames := receive(b, 1, 500 * time.Millisecond)
	for f in frames {
		if f.msg.id == probe.id && f.msg.len == 2 && f.msg.data[0] == 0xDE && f.msg.data[1] == 0xAD {
			return true
		}
	}
	return false
}

// Resolves a loopback pair, or returns ok=false and logs why the test is skipped.
loopback_pair :: proc() -> (a, b: pcan.Handle, ok: bool) {
	a, b, ok = two_devices()
	if !ok {
		skip("needs two PCAN-USB devices")
		return
	}
	// The loopback contact is intermittent on this wiring, so allow a few attempts.
	for _ in 0 ..< 3 {
		if probe_loopback(a, b) do return
	}
	skip("two devices present but not looped back to each other")
	ok = false
	return
}

// Opens a channel at the given rate. Caller must Uninitialize on success.
// Filters persist across Initialize/Uninitialize, so every open resets them to fully open.
open_channel :: proc(t: ^testing.T, ch: pcan.Handle, baud: pcan.Baudrate = pcan.BAUD_500K) -> bool {
	st := pcan.Initialize(ch, baud)
	testing.expectf(t, st == pcan.OK, "Initialize(%x) = 0x%x", u16(ch), u32(st))
	if st != pcan.OK do return false
	open := pcan.FILTER_OPEN
	pcan.SetValue(ch, pcan.PARAMETER_MESSAGE_FILTER, &open, size_of(open))
	return true
}

// Reads up to count frames, stopping early at timeout. Frames are returned in arrival order.
receive :: proc(ch: pcan.Handle, count: int, timeout: time.Duration, allocator := context.temp_allocator) -> []Frame {
	frames := make([dynamic]Frame, allocator)
	start := time.tick_now()
	for len(frames) < count && time.tick_since(start) < timeout {
		f: Frame
		st := pcan.Read(ch, &f.msg, &f.ts)
		switch st {
		case pcan.OK:
			append(&frames, f)
		case pcan.ERROR_QRCVEMPTY:
			time.sleep(POLL_INTERVAL)
		case:
			log.errorf("Read(%x) unexpected status 0x%x", u16(ch), u32(st))
			return frames[:]
		}
	}
	return frames[:]
}

drain :: proc(ch: pcan.Handle) {
	f: Frame
	for pcan.Read(ch, &f.msg, &f.ts) == pcan.OK {}
}

std_msg :: proc(id: u32, data: []u8) -> pcan.Msg {
	m := pcan.Msg{id = id, msgtype = pcan.MESSAGE_STANDARD, len = u8(len(data))}
	copy(m.data[:], data)
	return m
}
