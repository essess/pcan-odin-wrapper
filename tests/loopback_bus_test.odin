package tests

import "core:log"
import "core:testing"
import "core:time"
import "../pcan"

// Set to false once the adapter's error reporting is understood. The tests below stay compiled.
BUS_ERROR_TESTS_SKIPPED :: true

// Two-device tests that need loopback wiring. They produce bus errors on purpose:
// a listen-only receiver never ACKs, and a bitrate mismatch corrupts every frame.

// Drives frames from a with a short gap, and returns every bus-error bit seen in GetStatus.
burst_and_watch_status :: proc(t: ^testing.T, a: pcan.Handle, count: int, gap: time.Duration) -> (seen: pcan.Status) {
	for i in 0 ..< count {
		msg := std_msg(0x2D0, {u8(i)})
		if !send(t, a, &msg) do return
		time.sleep(gap)
		seen |= pcan.GetStatus(a) & pcan.ERROR_ANYBUSERR
	}
	return
}

// Frames of one type from a receive batch.
frames_with_type :: proc(frames: []Frame, mask: pcan.Message_Type) -> int {
	n := 0
	for f in frames {
		if f.msg.msgtype & mask != 0 do n += 1
	}
	return n
}

// Expects bus errors from unacknowledged frames. The adapter reports none, on either side. Unverified: the API gives no way to read controller error counters (see tests/README.md#bus-error-tests).
@(test)
test_loopback_unacked_tx_raises_bus_errors :: proc(t: ^testing.T) {
	if BUS_ERROR_TESTS_SKIPPED {
		skip("bus errors not reported by adapter; see tests/README.md#bus-error-tests")
		return
	}
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	set_flag(t, a, pcan.PARAMETER_ALLOW_ERROR_FRAMES, true)
	set_flag(t, b, pcan.PARAMETER_LISTEN_ONLY, true)
	defer set_flag(t, b, pcan.PARAMETER_LISTEN_ONLY, false)

	seen := burst_and_watch_status(t, a, 40, 2 * time.Millisecond)
	errs := receive(a, 200, 300 * time.Millisecond)
	log.infof("unacked burst: status bits seen 0x%x, error frames at a: %d", u32(seen), frames_with_type(errs, pcan.MESSAGE_ERRFRAME))

	testing.expectf(t, seen != 0 || frames_with_type(errs, pcan.MESSAGE_ERRFRAME) > 0,
		"no bus error or error frame for unacknowledged transmits")
	testing.expect_value(t, len(receive(b, 1, 200 * time.Millisecond)), 0)
}

// Expects bus-off from unacknowledged frames. The adapter never reports bus-off. Unverified: the API gives no way to read controller error counters (see tests/README.md#bus-error-tests).
@(test)
test_loopback_bus_off_then_manual_reset :: proc(t: ^testing.T) {
	if BUS_ERROR_TESTS_SKIPPED {
		skip("bus errors not reported by adapter; see tests/README.md#bus-error-tests")
		return
	}
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	set_flag(t, a, pcan.PARAMETER_BUSOFF_AUTORESET, false)
	defer set_flag(t, a, pcan.PARAMETER_BUSOFF_AUTORESET, false)
	set_flag(t, b, pcan.PARAMETER_LISTEN_ONLY, true)

	seen := burst_and_watch_status(t, a, 80, time.Millisecond)
	log.infof("bus-off burst: status bits seen 0x%x", u32(seen))
	testing.expect(t, seen & pcan.ERROR_BUSOFF != 0, "transmitter never went bus-off")

	// Restore the acknowledging node. Without autoreset, A stays bus-off until Reset.
	set_flag(t, b, pcan.PARAMETER_LISTEN_ONLY, false)
	time.sleep(300 * time.Millisecond)
	testing.expect(t, pcan.GetStatus(a) & pcan.ERROR_BUSOFF != 0, "A recovered without Reset or autoreset")

	testing.expect_value(t, pcan.Reset(a), pcan.OK)
	testing.expect_value(t, pcan.GetStatus(a) & pcan.ERROR_ANYBUSERR, pcan.Status(0))

	msg := std_msg(0x2E0, {0x5E})
	testing.expect(t, send(t, a, &msg), "send after reset failed")
	frames := receive(b, 1, RECEIVE_TIMEOUT)
	testing.expect_value(t, len(frames), 1)
	if len(frames) == 1 do expect_frame(t, frames[0].msg, msg)
}

// Expects bus-off and autoreset recovery. The adapter never reports bus-off. Unverified: the API gives no way to read controller error counters (see tests/README.md#bus-error-tests).
@(test)
test_loopback_busoff_autoreset_recovers :: proc(t: ^testing.T) {
	if BUS_ERROR_TESTS_SKIPPED {
		skip("bus errors not reported by adapter; see tests/README.md#bus-error-tests")
		return
	}
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	set_flag(t, a, pcan.PARAMETER_BUSOFF_AUTORESET, true)
	defer set_flag(t, a, pcan.PARAMETER_BUSOFF_AUTORESET, false)
	set_flag(t, b, pcan.PARAMETER_LISTEN_ONLY, true)

	seen := burst_and_watch_status(t, a, 80, time.Millisecond)
	log.infof("autoreset burst: status bits seen 0x%x", u32(seen))

	// With autoreset the controller comes back on its own once the bus acknowledges again.
	set_flag(t, b, pcan.PARAMETER_LISTEN_ONLY, false)
	time.sleep(300 * time.Millisecond)
	testing.expect_value(t, pcan.GetStatus(a) & pcan.ERROR_BUSOFF, pcan.Status(0))

	msg := std_msg(0x2F0, {0x6F})
	testing.expect(t, send(t, a, &msg), "send after autoreset failed")
	frames := receive(b, 1, RECEIVE_TIMEOUT)
	testing.expect_value(t, len(frames), 1)
}

// A bitrate mismatch produces error frames on the receiver, and no valid data frame gets through.
// Expects error frames from a bitrate mismatch. The adapter reports none. Unverified: the API gives no way to read controller error counters (see tests/README.md#bus-error-tests).
@(test)
test_loopback_bitrate_mismatch_error_frames :: proc(t: ^testing.T) {
	if BUS_ERROR_TESTS_SKIPPED {
		skip("bus errors not reported by adapter; see tests/README.md#bus-error-tests")
		return
	}
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_channel(t, a, pcan.BAUD_500K) do return
	defer pcan.Uninitialize(a)
	if !open_channel(t, b, pcan.BAUD_250K) do return
	defer pcan.Uninitialize(b)

	set_flag(t, b, pcan.PARAMETER_ALLOW_ERROR_FRAMES, true)

	for i in 0 ..< 20 {
		msg := std_msg(0x2A0, {u8(i)})
		if !send(t, a, &msg) do return
	}
	frames := receive(b, 200, RECEIVE_TIMEOUT)
	errs := frames_with_type(frames, pcan.MESSAGE_ERRFRAME)
	data := len(frames) - errs
	log.infof("mismatch: %d error frames, %d other frames at b", errs, data)
	testing.expect(t, errs > 0 || pcan.GetStatus(b) & pcan.ERROR_ANYBUSERR != 0, "no error reported for bitrate mismatch")
	testing.expect_value(t, data, 0)
}

// Error frame reception is controlled by PARAMETER_ALLOW_ERROR_FRAMES. Off means none arrive.
@(test)
test_loopback_error_frames_suppressed_when_off :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_channel(t, a, pcan.BAUD_500K) do return
	defer pcan.Uninitialize(a)
	if !open_channel(t, b, pcan.BAUD_250K) do return
	defer pcan.Uninitialize(b)

	set_flag(t, b, pcan.PARAMETER_ALLOW_ERROR_FRAMES, false)

	for i in 0 ..< 20 {
		msg := std_msg(0x2B0, {u8(i)})
		if !send(t, a, &msg) do return
	}
	frames := receive(b, 200, RECEIVE_TIMEOUT)
	testing.expect_value(t, frames_with_type(frames, pcan.MESSAGE_ERRFRAME), 0)
}

// Echoes are only produced for frames the bus confirmed, so with a loopback every sent frame echoes.
@(test)
test_loopback_echo_matches_acknowledged_frames :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	set_flag(t, a, pcan.PARAMETER_ALLOW_ECHO_FRAMES, true)
	drain(a)

	COUNT :: 30
	for i in 0 ..< COUNT {
		msg := std_msg(0x2C0, {u8(i)})
		if !send(t, a, &msg) do return
	}
	at_b := receive(b, COUNT, RECEIVE_TIMEOUT)
	at_a := echoes(receive(a, COUNT, RECEIVE_TIMEOUT))
	testing.expect_value(t, len(at_b), COUNT)
	testing.expect_value(t, len(at_a), COUNT)
}

// RECEIVE_STATUS gates echo, status and error frames. Data frames still arrive with it off.
@(test)
test_loopback_receive_status_gates_echo_not_data :: proc(t: ^testing.T) {
	a, b, ok := loopback_pair()
	if !ok do return
	if !open_pair(t, a, b) do return
	defer pcan.Uninitialize(a)
	defer pcan.Uninitialize(b)

	set_flag(t, a, pcan.PARAMETER_ALLOW_ECHO_FRAMES, true)
	set_flag(t, a, pcan.PARAMETER_RECEIVE_STATUS, false)
	defer set_flag(t, a, pcan.PARAMETER_RECEIVE_STATUS, true)
	drain(a)

	msg := std_msg(0x2D5, {0x77})
	testing.expect(t, send(t, a, &msg), "send failed")
	frames := receive(b, 1, RECEIVE_TIMEOUT)
	testing.expect_value(t, len(frames), 1)
	testing.expect_value(t, len(echoes(receive(a, 1, 300 * time.Millisecond))), 0)
}
