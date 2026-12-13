package tests

import "core:log"
import "core:testing"
import "core:time"
import "../pcan"

probe_scenario :: proc(t: ^testing.T, a, b: pcan.Handle, label: string, b_listen: bool, b_baud: pcan.Baudrate) {
	if !open_channel(t, a, pcan.BAUD_500K) do return
	defer pcan.Uninitialize(a)
	if !open_channel(t, b, b_baud) do return
	defer pcan.Uninitialize(b)

	set_flag(t, a, pcan.PARAMETER_ALLOW_ECHO_FRAMES, true)
	set_flag(t, a, pcan.PARAMETER_ALLOW_ERROR_FRAMES, true)
	set_flag(t, a, pcan.PARAMETER_ALLOW_STATUS_FRAMES, true)
	set_flag(t, b, pcan.PARAMETER_ALLOW_ERROR_FRAMES, true)
	set_flag(t, b, pcan.PARAMETER_ALLOW_STATUS_FRAMES, true)
	set_flag(t, b, pcan.PARAMETER_LISTEN_ONLY, b_listen)
	defer set_flag(t, b, pcan.PARAMETER_LISTEN_ONLY, false)
	drain(a)
	drain(b)

	seen_a, seen_b: pcan.Status
	for i in 0 ..< 30 {
		msg := std_msg(0x3A0, {u8(i)})
		if pcan.Write(a, &msg) != pcan.OK do log.infof("write %d failed", i)
		time.sleep(3 * time.Millisecond)
		seen_a |= pcan.GetStatus(a)
		seen_b |= pcan.GetStatus(b)
	}
	at_a := receive(a, 300, 500 * time.Millisecond)
	at_b := receive(b, 300, 100 * time.Millisecond)

	echo_a, err_a, status_a, data_a := 0, 0, 0, 0
	for f in at_a {
		switch {
		case f.msg.msgtype & pcan.MESSAGE_ECHO != 0: echo_a += 1
		case f.msg.msgtype & pcan.MESSAGE_ERRFRAME != 0: err_a += 1
		case f.msg.msgtype & pcan.MESSAGE_STATUS != 0: status_a += 1
		case: data_a += 1
		}
	}
	err_b, data_b := 0, 0
	for f in at_b {
		if f.msg.msgtype & pcan.MESSAGE_ERRFRAME != 0 do err_b += 1
		else do data_b += 1
	}
	log.infof("[%s] a: echo=%d err=%d status=%d data=%d, statusbits=0x%x | b: err=%d data=%d, statusbits=0x%x",
		label, echo_a, err_a, status_a, data_a, u32(seen_a), err_b, data_b, u32(seen_b))
}

@(test)
test_probe_bus_scenarios :: proc(t: ^testing.T) {
	a, b, ok := two_devices()
	if !ok {
		skip("needs two devices")
		return
	}
	probe_scenario(t, a, b, "both normal 500K", false, pcan.BAUD_500K)
	probe_scenario(t, a, b, "b listen-only 500K", true, pcan.BAUD_500K)
	probe_scenario(t, a, b, "b normal 250K", false, pcan.BAUD_250K)
	probe_scenario(t, a, b, "both normal 500K again", false, pcan.BAUD_500K)
}
