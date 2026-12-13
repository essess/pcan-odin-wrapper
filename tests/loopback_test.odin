package tests

import "core:log"
import "core:testing"
import "core:time"
import "../pcan"

// Each test needs two PCAN-USB devices wired to the same bus. Without that they skip.

RECEIVE_TIMEOUT :: 2 * time.Second

// Writes a frame, retrying while the transmit queue is full.
send :: proc(t: ^testing.T, ch: pcan.Handle, msg: ^pcan.Msg) -> bool {
	for _ in 0 ..< 5000 {
		st := pcan.Write(ch, msg)
		if st == pcan.OK do return true
		if st != pcan.ERROR_XMTFULL {
			testing.expectf(t, false, "Write(%x) = 0x%x", u16(ch), u32(st))
			return false
		}
		time.sleep(POLL_INTERVAL)
	}
	testing.expectf(t, false, "Write(%x) stayed XMTFULL", u16(ch))
	return false
}

expect_frame :: proc(t: ^testing.T, got: pcan.Msg, want: pcan.Msg) {
	testing.expect_value(t, got.id, want.id)
	testing.expect_value(t, got.len, want.len)
	testing.expect_value(t, got.msgtype & pcan.MESSAGE_EXTENDED, want.msgtype & pcan.MESSAGE_EXTENDED)
	testing.expect_value(t, got.msgtype & pcan.MESSAGE_RTR, want.msgtype & pcan.MESSAGE_RTR)
	if want.msgtype & pcan.MESSAGE_RTR == 0 {
		testing.expect_value(t, got.data, want.data)
	}
}

// Opens a and b at the same rate. Caller must close both.
open_pair :: proc(t: ^testing.T, a, b: pcan.Handle, baud: pcan.Baudrate = pcan.BAUD_500K) -> bool {
	if !open_channel(t, a, baud) do return false
	if !open_channel(t, b, baud) {
		pcan.Uninitialize(a)
		return false
	}
	drain(a)
	drain(b)
	return true
}

@(test)
test_loopback_standard_both_ways :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	for dir in ([2][2]pcan.Handle{{a, b}, {b, a}}) {
		src, dst := dir[0], dir[1]
		want := std_msg(0x321, {0x11, 0x22, 0x33, 0x44})
		testing.expect(t, send(t, src, &want), "send failed")
		frames := receive(dst, 1, RECEIVE_TIMEOUT)
		testing.expect_value(t, len(frames), 1)
		if len(frames) == 1 do expect_frame(t, frames[0].msg, want)
	}
}

@(test)
test_loopback_extended_frames :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	want := pcan.Msg{id = 0x1ABCDEF0 & 0x1FFFFFFF, msgtype = pcan.MESSAGE_EXTENDED, len = 8, data = {1, 2, 3, 4, 5, 6, 7, 8}}
	testing.expect(t, send(t, a, &want), "send failed")
	frames := receive(b, 1, RECEIVE_TIMEOUT)
	testing.expect_value(t, len(frames), 1)
	if len(frames) == 1 do expect_frame(t, frames[0].msg, want)
}

@(test)
test_loopback_id_boundaries :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	cases := [?]pcan.Msg{
		{id = 0x000, msgtype = pcan.MESSAGE_STANDARD, len = 1, data = {0xA5, 0, 0, 0, 0, 0, 0, 0}},
		{id = 0x7FF, msgtype = pcan.MESSAGE_STANDARD, len = 1, data = {0x5A, 0, 0, 0, 0, 0, 0, 0}},
		{id = 0x00000000, msgtype = pcan.MESSAGE_EXTENDED, len = 1, data = {0x01, 0, 0, 0, 0, 0, 0, 0}},
		{id = 0x1FFFFFFF, msgtype = pcan.MESSAGE_EXTENDED, len = 1, data = {0xFE, 0, 0, 0, 0, 0, 0, 0}},
	}
	for c in cases {
		want := c
		testing.expect(t, send(t, a, &want), "send failed")
		frames := receive(b, 1, RECEIVE_TIMEOUT)
		testing.expectf(t, len(frames) == 1, "id 0x%x not received", want.id)
		if len(frames) == 1 do expect_frame(t, frames[0].msg, want)
	}
}

@(test)
test_loopback_dlc_range :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	for n in 0 ..= 8 {
		data: [8]u8
		for i in 0 ..< n do data[i] = u8(0xC0 + i)
		want := pcan.Msg{id = 0x200 + u32(n), msgtype = pcan.MESSAGE_STANDARD, len = u8(n), data = data}
		testing.expect(t, send(t, a, &want), "send failed")
		frames := receive(b, 1, RECEIVE_TIMEOUT)
		testing.expectf(t, len(frames) == 1, "DLC %d not received", n)
		if len(frames) == 1 do expect_frame(t, frames[0].msg, want)
	}
}

@(test)
test_loopback_rtr_frame :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	want := pcan.Msg{id = 0x155, msgtype = pcan.MESSAGE_RTR, len = 2}
	testing.expect(t, send(t, a, &want), "send failed")
	frames := receive(b, 1, RECEIVE_TIMEOUT)
	testing.expect_value(t, len(frames), 1)
	if len(frames) == 1 do expect_frame(t, frames[0].msg, want)
}

@(test)
test_loopback_fifo_order_and_count :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	COUNT :: 200
	for i in 0 ..< COUNT {
		msg := std_msg(0x300, {u8(i), u8(i >> 8)})
		if !send(t, a, &msg) do return
	}
	frames := receive(b, COUNT, 5 * time.Second)
	testing.expect_value(t, len(frames), COUNT)
	for f, i in frames {
		testing.expectf(t, f.msg.data[0] == u8(i), "frame %d out of order: payload %d", i, f.msg.data[0])
	}
}

@(test)
test_loopback_timestamps_monotonic :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	COUNT :: 20
	for i in 0 ..< COUNT {
		msg := std_msg(0x400, {u8(i)})
		if !send(t, a, &msg) do return
		time.sleep(2 * time.Millisecond)
	}
	frames := receive(b, COUNT, RECEIVE_TIMEOUT)
	testing.expect_value(t, len(frames), COUNT)

	prev: u64
	for f, i in frames {
		now := u64(f.ts.millis_overflow) * (1 << 32) * 1000 + u64(f.ts.millis) * 1000 + u64(f.ts.micros)
		testing.expectf(t, i == 0 || now > prev, "timestamp %d not increasing (%d after %d)", i, now, prev)
		prev = now
	}
	if len(frames) >= 2 {
		span := (u64(frames[len(frames) - 1].ts.millis) - u64(frames[0].ts.millis))
		log.infof("timestamp span across %d frames: %d ms", len(frames), span)
	}
}

@(test)
test_loopback_filter_custom_range :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	testing.expect_value(t, pcan.FilterMessages(b, 0x100, 0x1FF, pcan.MODE_STANDARD), pcan.OK)
	for id in ([4]u32{0x0FF, 0x100, 0x1FF, 0x200}) {
		msg := std_msg(id, {1})
		if !send(t, a, &msg) do return
	}
	frames := receive(b, 4, RECEIVE_TIMEOUT)
	testing.expect_value(t, len(frames), 2)
	if len(frames) == 2 {
		testing.expect_value(t, frames[0].msg.id, u32(0x100))
		testing.expect_value(t, frames[1].msg.id, u32(0x1FF))
	}

	// A second call widens the filter rather than replacing it.
	testing.expect_value(t, pcan.FilterMessages(b, 0x200, 0x2FF, pcan.MODE_STANDARD), pcan.OK)
	msg := std_msg(0x2AA, {9})
	testing.expect(t, send(t, a, &msg), "send failed")
	frames = receive(b, 1, RECEIVE_TIMEOUT)
	testing.expect_value(t, len(frames), 1)
}

@(test)
test_loopback_filter_extended_range :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	testing.expect_value(t, pcan.FilterMessages(b, 0x1000000, 0x10FFFFF, pcan.MODE_EXTENDED), pcan.OK)
	for id in ([2]u32{0x1000001, 0x1200000}) {
		msg := pcan.Msg{id = id, msgtype = pcan.MESSAGE_EXTENDED, len = 1, data = {1, 0, 0, 0, 0, 0, 0, 0}}
		if !send(t, a, &msg) do return
	}
	frames := receive(b, 2, RECEIVE_TIMEOUT)
	testing.expect_value(t, len(frames), 1)
	if len(frames) == 1 do testing.expect_value(t, frames[0].msg.id, u32(0x1000001))
}

@(test)
test_loopback_filter_closed :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	closed := pcan.FILTER_CLOSE
	testing.expect_value(t, pcan.SetValue(b, pcan.PARAMETER_MESSAGE_FILTER, &closed, size_of(closed)), pcan.OK)
	msg := std_msg(0x123, {7})
	testing.expect(t, send(t, a, &msg), "send failed")
	frames := receive(b, 1, 300 * time.Millisecond)
	testing.expect_value(t, len(frames), 0)
}

@(test)
test_loopback_bitrates :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	bauds := [?]pcan.Baudrate{pcan.BAUD_1M, pcan.BAUD_500K, pcan.BAUD_250K, pcan.BAUD_125K}
	for baud in bauds {
		if !open_pair(t, a, b, baud) do continue
		msg := std_msg(0x0AB, {0x42, 0x24})
		testing.expectf(t, send(t, a, &msg), "send at baud 0x%x failed", u16(baud))
		frames := receive(b, 1, RECEIVE_TIMEOUT)
		testing.expectf(t, len(frames) == 1, "frame not received at baud 0x%x", u16(baud))
		if len(frames) == 1 do expect_frame(t, frames[0].msg, msg)
		pcan.Uninitialize(a)
		pcan.Uninitialize(b)
	}
}

// A listen-only node does not acknowledge frames. With no other node on the bus to ACK,
// a frame from a is never valid, so the listen-only b must receive nothing.
@(test)
test_loopback_listen_only_does_not_ack :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	on := pcan.PARAMETER_ON
	testing.expect_value(t, pcan.SetValue(b, pcan.PARAMETER_LISTEN_ONLY, &on, size_of(on)), pcan.OK)
	defer {
		off := pcan.PARAMETER_OFF
		pcan.SetValue(b, pcan.PARAMETER_LISTEN_ONLY, &off, size_of(off))
	}

	msg := std_msg(0x0C3, {0xBE, 0xEF})
	testing.expect(t, send(t, a, &msg), "send failed")
	frames := receive(b, 1, 500 * time.Millisecond)
	testing.expect_value(t, len(frames), 0)
}

@(test)
test_loopback_reset_flushes_queue :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	for i in 0 ..< 5 {
		msg := std_msg(0x0D0, {u8(i)})
		if !send(t, a, &msg) do return
	}
	time.sleep(100 * time.Millisecond)
	testing.expect_value(t, pcan.Reset(b), pcan.OK)

	msg: pcan.Msg
	ts: pcan.Timestamp
	testing.expect_value(t, pcan.Read(b, &msg, &ts), pcan.ERROR_QRCVEMPTY)
}

@(test)
test_loopback_status_after_traffic :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	msg := std_msg(0x0E0, {1, 2, 3})
	testing.expect(t, send(t, a, &msg), "send failed")
	receive(b, 1, RECEIVE_TIMEOUT)
	testing.expect_value(t, pcan.GetStatus(a), pcan.OK)
	testing.expect_value(t, pcan.GetStatus(b), pcan.OK)
}

@(test)
test_loopback_stress_both_ways :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	BATCHES :: 10
	BATCH :: 50
	got_b, got_a: int
	for _ in 0 ..< BATCHES {
		for i in 0 ..< BATCH {
			ma := std_msg(0x500, {u8(i)})
			mb := std_msg(0x501, {u8(i)})
			if !send(t, a, &ma) do return
			if !send(t, b, &mb) do return
		}
		got_b += len(receive(b, BATCH, RECEIVE_TIMEOUT))
		got_a += len(receive(a, BATCH, RECEIVE_TIMEOUT))
	}
	testing.expect_value(t, got_b, BATCHES * BATCH)
	testing.expect_value(t, got_a, BATCHES * BATCH)
	log.infof("stress: %d/%d frames at b, %d/%d at a", got_b, BATCHES * BATCH, got_a, BATCHES * BATCH)
}
