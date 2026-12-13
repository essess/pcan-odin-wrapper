package tests

import "core:sync"
import "core:testing"
import "core:time"
import "../pcan"

// Tests for the event-driven receiver (pcan.start_receiver).

Collector :: struct {
	count: int,
	ids:   [512]u32,
	first: [512]u8,
}

collect :: proc(msg: pcan.Msg, ts: pcan.Timestamp, user: rawptr) {
	c := cast(^Collector)user
	i := sync.atomic_add(&c.count, 1)
	if i < len(c.ids) {
		c.ids[i] = msg.id
		c.first[i] = msg.data[0]
	}
}

@(test)
test_receive_callback_delivers_frames :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	c: Collector
	r, st := pcan.start_receiver(b, collect, &c)
	testing.expect_value(t, st, pcan.OK)
	if st != pcan.OK do return

	COUNT :: 50
	for i in 0 ..< COUNT {
		msg := std_msg(0x4A0 + u32(i), {u8(i)})
		if !send(t, a, &msg) {
			pcan.stop_receiver(r)
			return
		}
	}

	start := time.tick_now()
	for sync.atomic_load(&c.count) < COUNT && time.tick_since(start) < 3 * time.Second {
		time.sleep(time.Millisecond)
	}
	pcan.stop_receiver(r)

	testing.expect_value(t, sync.atomic_load(&c.count), COUNT)
	for i in 0 ..< min(COUNT, len(c.ids)) {
		testing.expectf(t, c.ids[i] == 0x4A0 + u32(i), "frame %d id 0x%x", i, c.ids[i])
		testing.expectf(t, c.first[i] == u8(i), "frame %d payload %d", i, c.first[i])
	}
}

@(test)
test_receive_stop_is_prompt :: proc(t: ^testing.T) {
	ch, ok := first_device()
	if !ok {
		skip("needs one PCAN-USB device")
		return
	}
	if !open_channel(t, ch) do return
	defer pcan.Uninitialize(ch)

	c: Collector
	r, st := pcan.start_receiver(ch, collect, &c)
	testing.expect_value(t, st, pcan.OK)
	if st != pcan.OK do return

	time.sleep(50 * time.Millisecond)
	start := time.tick_now()
	pcan.stop_receiver(r)
	elapsed := time.tick_since(start)
	testing.expectf(t, elapsed < time.Second, "stop took %v", elapsed)
	testing.expect_value(t, sync.atomic_load(&c.count), 0)
}

@(test)
test_receive_silent_after_stop :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	c: Collector
	r, st := pcan.start_receiver(b, collect, &c)
	testing.expect_value(t, st, pcan.OK)
	if st != pcan.OK do return
	pcan.stop_receiver(r)

	for i in 0 ..< 20 {
		msg := std_msg(0x4B0, {u8(i)})
		if !send(t, a, &msg) do return
	}
	time.sleep(300 * time.Millisecond)
	testing.expect_value(t, sync.atomic_load(&c.count), 0)
}
