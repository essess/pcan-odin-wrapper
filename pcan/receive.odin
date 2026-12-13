package pcan

import "core:sync"
import "core:thread"
import win "core:sys/windows"

Receive_Proc :: proc(msg: Msg, ts: Timestamp, user: rawptr)

// Waits on a Windows event that the driver signals when frames arrive, and calls on_frame for each.
// The callback runs on the receiver's thread. It must not call Uninitialize or stop_receiver.
Receiver :: struct {
	channel:  Handle,
	event:    win.HANDLE,
	on_frame: Receive_Proc,
	user:     rawptr,
	stop:     bool,
	thread:   ^thread.Thread,
}

// Starts a receiver for an initialized channel. Stop it with stop_receiver before Uninitialize.
start_receiver :: proc(ch: Handle, on_frame: Receive_Proc, user: rawptr = nil) -> (r: ^Receiver, st: Status) {
	event := win.CreateEventW(nil, false, false, nil)
	if event == nil do return nil, ERROR_RESOURCE

	h := event
	st = SetValue(ch, PARAMETER_RECEIVE_EVENT, &h, size_of(h))
	if st != OK {
		win.CloseHandle(event)
		return nil, st
	}

	r = new(Receiver)
	r^ = Receiver{channel = ch, event = event, on_frame = on_frame, user = user}
	r.thread = thread.create_and_start_with_poly_data(r, receiver_loop)
	return r, OK
}

stop_receiver :: proc(r: ^Receiver) {
	sync.atomic_store(&r.stop, true)
	win.SetEvent(r.event)
	thread.join(r.thread)
	thread.destroy(r.thread)

	detach: win.HANDLE
	SetValue(r.channel, PARAMETER_RECEIVE_EVENT, &detach, size_of(detach))
	win.CloseHandle(r.event)
	free(r)
}

@(private = "file")
receiver_loop :: proc(r: ^Receiver) {
	for !sync.atomic_load(&r.stop) {
		// The timeout bounds how long a stop request can wait if the event is not signaled.
		win.WaitForSingleObject(r.event, 100)
		for {
			msg: Msg
			ts: Timestamp
			st := Read(r.channel, &msg, &ts)
			if st != OK do break
			r.on_frame(msg, ts, r.user)
		}
	}
}
