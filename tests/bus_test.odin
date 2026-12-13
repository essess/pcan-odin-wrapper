package tests

import "core:log"
import "core:testing"
import "core:time"
import "../pcan"

// Tests for transmit echoes, status and error reporting, and listen-only behavior.
// Echo tests need a second device acknowledging transmits (see loopback_pair); the rest run on one device.

set_flag :: proc(t: ^testing.T, ch: pcan.Handle, param: pcan.Parameter, on: bool) {
	v: u8 = pcan.PARAMETER_ON if on else pcan.PARAMETER_OFF
	st := pcan.SetValue(ch, param, &v, size_of(v))
	testing.expectf(t, st == pcan.OK, "SetValue(0x%x, %d) = 0x%x", u8(param), v, u32(st))
}

// Keeps only echo frames (transmit confirmations) from a receive batch.
echoes :: proc(frames: []Frame) -> [dynamic]Frame {
	out := make([dynamic]Frame, context.temp_allocator)
	for f in frames {
		if f.msg.msgtype & pcan.MESSAGE_ECHO != 0 do append(&out, f)
	}
	return out
}

// Sends one frame and returns the echo that comes back, if any.
send_echo :: proc(t: ^testing.T, ch: pcan.Handle, msg: pcan.Msg) -> (Frame, bool) {
	m := msg
	if !send(t, ch, &m) do return {}, false
	got := echoes(receive(ch, 1, RECEIVE_TIMEOUT))
	if len(got) != 1 do return {}, false
	return got[0], true
}

// open_channel with echo turned on. Caller must Uninitialize.
open_echo :: proc(t: ^testing.T, ch: pcan.Handle, baud: pcan.Baudrate = pcan.BAUD_500K) -> bool {
	if !open_channel(t, ch, baud) do return false
	set_flag(t, ch, pcan.PARAMETER_ALLOW_ECHO_FRAMES, true)
	drain(ch)
	return true
}

// Opens a and b (b acknowledges a's frames) with echo on for a. Caller must Uninitialize both.
open_echo_pair :: proc(t: ^testing.T, a, b: pcan.Handle, baud: pcan.Baudrate = pcan.BAUD_500K) -> bool {
	if !open_pair(t, a, b, baud) do return false
	set_flag(t, a, pcan.PARAMETER_ALLOW_ECHO_FRAMES, true)
	drain(a)
	return true
}

@(test)
test_echo_off_then_on :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_echo_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)
	ch := a

	set_flag(t, ch, pcan.PARAMETER_ALLOW_ECHO_FRAMES, false)
	msg := std_msg(0x111, {1})
	testing.expect(t, send(t, ch, &msg), "send failed")
	testing.expect_value(t, len(echoes(receive(ch, 1, 300 * time.Millisecond))), 0)

	set_flag(t, ch, pcan.PARAMETER_ALLOW_ECHO_FRAMES, true)
	testing.expect(t, send(t, ch, &msg), "send failed")
	testing.expect_value(t, len(echoes(receive(ch, 1, RECEIVE_TIMEOUT))), 1)
}

@(test)
test_echo_standard_content :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_echo_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)
	ch := a

	want := std_msg(0x321, {0x11, 0x22, 0x33, 0x44})
	f, got := send_echo(t, ch, want)
	testing.expect(t, got, "no echo for standard frame")
	if got {
		expect_frame(t, f.msg, want)
		testing.expect(t, f.msg.msgtype & pcan.MESSAGE_ECHO != 0, "echo flag not set")
	}
}

@(test)
test_echo_extended_and_rtr :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_echo_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)
	ch := a

	ext := pcan.Msg{id = 0x1ABCDE, msgtype = pcan.MESSAGE_EXTENDED, len = 3, data = {7, 8, 9, 0, 0, 0, 0, 0}}
	f, got := send_echo(t, ch, ext)
	testing.expect(t, got, "no echo for extended frame")
	if got do expect_frame(t, f.msg, ext)

	rtr := pcan.Msg{id = 0x155, msgtype = pcan.MESSAGE_RTR, len = 2}
	f, got = send_echo(t, ch, rtr)
	testing.expect(t, got, "no echo for RTR frame")
	if got do expect_frame(t, f.msg, rtr)
}

@(test)
test_echo_dlc_and_id_boundaries :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_echo_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)
	ch := a

	for n in 0 ..= 8 {
		data: [8]u8
		for i in 0 ..< n do data[i] = u8(0xA0 + i)
		want := pcan.Msg{id = 0x400 + u32(n), msgtype = pcan.MESSAGE_STANDARD, len = u8(n), data = data}
		f, got := send_echo(t, ch, want)
		testing.expectf(t, got, "no echo for DLC %d", n)
		if got do expect_frame(t, f.msg, want)
	}
	for id in ([2]u32{0x000, 0x7FF}) {
		want := std_msg(id, {0x5A})
		f, got := send_echo(t, ch, want)
		testing.expectf(t, got, "no echo for id 0x%x", id)
		if got do expect_frame(t, f.msg, want)
	}
	for id in ([2]u32{0x00000000, 0x1FFFFFFF}) {
		want := pcan.Msg{id = id, msgtype = pcan.MESSAGE_EXTENDED, len = 1, data = {0xC3, 0, 0, 0, 0, 0, 0, 0}}
		f, got := send_echo(t, ch, want)
		testing.expectf(t, got, "no echo for extended id 0x%x", id)
		if got do expect_frame(t, f.msg, want)
	}
}

@(test)
test_echo_fifo_and_timestamps :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_echo_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)
	ch := a

	BATCHES :: 4
	BATCH :: 50
	seq: u8
	total: int
	prev: u64
	for _ in 0 ..< BATCHES {
		for _ in 0 ..< BATCH {
			msg := std_msg(0x330, {seq})
			if !send(t, ch, &msg) do return
			seq += 1
		}
		frames := echoes(receive(ch, BATCH, RECEIVE_TIMEOUT))
		testing.expectf(t, len(frames) == BATCH, "batch got %d of %d echoes", len(frames), BATCH)
		for f in frames {
			testing.expectf(t, f.msg.data[0] == u8(total), "echo %d out of order: %d", total, f.msg.data[0])
			now := u64(f.ts.millis_overflow) * (1 << 32) * 1000 + u64(f.ts.millis) * 1000 + u64(f.ts.micros)
			testing.expectf(t, total == 0 || now >= prev, "echo timestamp went backwards at %d", total)
			prev = now
			total += 1
		}
	}
	log.infof("echoed %d frames in order", total)
}

@(test)
test_echo_each_bitrate :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	bauds := [?]pcan.Baudrate{pcan.BAUD_1M, pcan.BAUD_500K, pcan.BAUD_250K, pcan.BAUD_125K, pcan.BAUD_50K}
	for baud in bauds {
		if !open_echo_pair(t, a, b, baud) do continue
		msg := std_msg(0x0B0, {0x42})
		_, got := send_echo(t, a, msg)
		testing.expectf(t, got, "no echo at baud 0x%x", u16(baud))
		pcan.Uninitialize(a)
		pcan.Uninitialize(b)
	}
}

// Frames sent with no other node to acknowledge them. The adapter should not report a bus error
// or an error/status frame for them, and GetStatus should stay clean. This is deterministic on this wiring.
@(test)
test_unacked_tx_reports_no_bus_error :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	if !open_echo(t, ch) do return
	defer pcan.Uninitialize(ch)

	set_flag(t, ch, pcan.PARAMETER_ALLOW_ERROR_FRAMES, true)
	set_flag(t, ch, pcan.PARAMETER_ALLOW_STATUS_FRAMES, true)

	COUNT :: 40
	for i in 0 ..< COUNT {
		msg := std_msg(0x0F0, {u8(i)})
		if !send(t, ch, &msg) do return
		time.sleep(20 * time.Millisecond)
	}
	frames := receive(ch, 4 * COUNT, RECEIVE_TIMEOUT)
	for f in frames {
		testing.expectf(t, f.msg.msgtype & (pcan.MESSAGE_ERRFRAME | pcan.MESSAGE_STATUS) == 0,
			"unexpected error/status frame type 0x%x", u8(f.msg.msgtype))
	}
	testing.expect_value(t, pcan.GetStatus(ch) & pcan.ERROR_ANYBUSERR, pcan.Status(0))
}

// Writes faster than the adapter can send. Write must only return OK or XMTFULL.
@(test)
test_transmit_flood_status_codes :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	if !open_echo(t, ch) do return
	defer pcan.Uninitialize(ch)

	accepted, full: int
	msg := std_msg(0x0A0, {0})
	for _ in 0 ..< 20000 {
		st := pcan.Write(ch, &msg)
		switch st {
		case pcan.OK:
			accepted += 1
		case pcan.ERROR_XMTFULL:
			full += 1
		case:
			testing.expectf(t, false, "unexpected Write status 0x%x", u32(st))
			return
		}
	}
	log.infof("flood: %d accepted, %d XMTFULL", accepted, full)
	testing.expect(t, accepted > 0, "nothing was accepted")
	time.sleep(500 * time.Millisecond)
	drain(ch)
	testing.expect_value(t, pcan.Write(ch, &msg), pcan.OK)
}

@(test)
test_reset_clears_echo_queue :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	if !open_echo(t, ch) do return
	defer pcan.Uninitialize(ch)

	for i in 0 ..< 5 {
		msg := std_msg(0x0C0, {u8(i)})
		if !send(t, ch, &msg) do return
	}
	time.sleep(100 * time.Millisecond)
	testing.expect_value(t, pcan.Reset(ch), pcan.OK)
	msg: pcan.Msg
	ts: pcan.Timestamp
	testing.expect_value(t, pcan.Read(ch, &msg, &ts), pcan.ERROR_QRCVEMPTY)
}

@(test)
test_receive_flags_roundtrip :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	flags := [?]pcan.Parameter{
		pcan.PARAMETER_ALLOW_ERROR_FRAMES,
		pcan.PARAMETER_ALLOW_STATUS_FRAMES,
		pcan.PARAMETER_ALLOW_ECHO_FRAMES,
		pcan.PARAMETER_RECEIVE_STATUS,
	}
	for param in flags {
		for on in ([2]bool{true, false}) {
			set_flag(t, ch, param, on)
			v: u8
			testing.expect_value(t, pcan.GetValue(ch, param, &v, size_of(v)), pcan.OK)
			testing.expectf(t, v == (pcan.PARAMETER_ON if on else pcan.PARAMETER_OFF), "param 0x%x read back %d", u8(param), v)
		}
	}
}

@(test)
test_busoff_autoreset_roundtrip :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	for on in ([2]bool{true, false}) {
		set_flag(t, ch, pcan.PARAMETER_BUSOFF_AUTORESET, on)
		v: u8
		testing.expect_value(t, pcan.GetValue(ch, pcan.PARAMETER_BUSOFF_AUTORESET, &v, size_of(v)), pcan.OK)
		testing.expect_value(t, v, pcan.PARAMETER_ON if on else pcan.PARAMETER_OFF)
	}
	set_flag(t, ch, pcan.PARAMETER_BUSOFF_AUTORESET, false)
}
