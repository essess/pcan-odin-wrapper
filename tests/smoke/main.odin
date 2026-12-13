package smoke

import "core:fmt"
import "../../pcan"

main :: proc() {
	text: [256]u8
	st := pcan.GetErrorText(pcan.OK, pcan.LANGUAGE_ENGLISH, &text[0])
	fmt.printfln("GetErrorText(OK) -> status 0x%x: %s", u32(st), cstring(&text[0]))

	version: [256]u8
	st = pcan.GetValue(pcan.USB_BUS1, pcan.PARAMETER_API_VERSION, &version[0], len(version))
	fmt.printfln("GetValue(API_VERSION) -> status 0x%x: %s", u32(st), cstring(&version[0]))

	st = pcan.Initialize(pcan.USB_BUS1, pcan.BAUD_500K)
	fmt.printfln("Initialize(USB_BUS1, 500K) -> status 0x%x", u32(st))
	if st == pcan.OK {
		msg: pcan.Msg
		ts: pcan.Timestamp
		st = pcan.Read(pcan.USB_BUS1, &msg, &ts)
		fmt.printfln("Read(USB_BUS1) -> status 0x%x", u32(st))
		pcan.Uninitialize(pcan.USB_BUS1)
	}
}
