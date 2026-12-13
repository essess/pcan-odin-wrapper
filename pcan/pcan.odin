package pcan

when ODIN_ARCH == .amd64 {
	foreign import pcan_lib "lib/x64/PCANBasic.lib"
} else when ODIN_ARCH == .i386 {
	foreign import pcan_lib "lib/x86/PCANBasic.lib"
} else when ODIN_ARCH == .arm64 {
	foreign import pcan_lib "lib/arm64/PCANBasic.lib"
} else {
	#panic("pcan: no PCANBasic.lib for this architecture")
}

Message_Type :: distinct u8

Handle :: distinct u16
Status :: distinct u32
Baudrate :: distinct u16
Parameter :: distinct u8

Msg :: struct {
	id:      u32,
	msgtype: Message_Type,
	len:     u8,
	data:    [8]u8,
}

Timestamp :: struct {
	millis:          u32,
	millis_overflow: u16,
	micros:          u16,
}

USB_BUS1  :: Handle(0x51)
USB_BUS2  :: Handle(0x52)
USB_BUS3  :: Handle(0x53)
USB_BUS4  :: Handle(0x54)
USB_BUS5  :: Handle(0x55)
USB_BUS6  :: Handle(0x56)
USB_BUS7  :: Handle(0x57)
USB_BUS8  :: Handle(0x58)
USB_BUS9  :: Handle(0x509)
USB_BUS10 :: Handle(0x50A)
USB_BUS11 :: Handle(0x50B)
USB_BUS12 :: Handle(0x50C)
USB_BUS13 :: Handle(0x50D)
USB_BUS14 :: Handle(0x50E)
USB_BUS15 :: Handle(0x50F)
USB_BUS16 :: Handle(0x510)

PARAMETER_DEVICE_ID              :: Parameter(0x01)
PARAMETER_MESSAGE_FILTER         :: Parameter(0x04)
PARAMETER_API_VERSION            :: Parameter(0x05)
PARAMETER_CHANNEL_VERSION        :: Parameter(0x06)
PARAMETER_BUSOFF_AUTORESET       :: Parameter(0x07)
PARAMETER_LISTEN_ONLY            :: Parameter(0x08)
PARAMETER_CHANNEL_CONDITION      :: Parameter(0x0D)
PARAMETER_HARDWARE_NAME          :: Parameter(0x0E)
PARAMETER_RECEIVE_STATUS         :: Parameter(0x0F)
PARAMETER_CONTROLLER_NUMBER      :: Parameter(0x10)
PARAMETER_CHANNEL_FEATURES       :: Parameter(0x16)
PARAMETER_BUSSPEED_NOMINAL       :: Parameter(0x1A)
PARAMETER_ALLOW_STATUS_FRAMES    :: Parameter(0x1E)
PARAMETER_ALLOW_RTR_FRAMES       :: Parameter(0x1F)
PARAMETER_ALLOW_ERROR_FRAMES     :: Parameter(0x20)
PARAMETER_ALLOW_ECHO_FRAMES      :: Parameter(0x2C)
PARAMETER_5VOLTS_POWER            :: Parameter(0x02)
PARAMETER_RECEIVE_EVENT           :: Parameter(0x03)
PARAMETER_ACCEPTANCE_FILTER_11BIT :: Parameter(0x22)
PARAMETER_ACCEPTANCE_FILTER_29BIT :: Parameter(0x23)
PARAMETER_CHANNEL_IDENTIFYING     :: Parameter(0x15)
PARAMETER_BITRATE_ADAPTING        :: Parameter(0x17)
PARAMETER_BITRATE_INFO_BTR        :: Parameter(0x18)
PARAMETER_FIRMWARE_VERSION        :: Parameter(0x29)
PARAMETER_HARD_RESET_STATUS       :: Parameter(0x2E)
PARAMETER_DEVICE_PART_NUMBER      :: Parameter(0x2D)
PARAMETER_DEVICE_GUID             :: Parameter(0x30)

PARAMETER_OFF :: u8(0x00)
PARAMETER_ON  :: u8(0x01)

CHANNEL_AVAILABLE :: u32(0x01)
CHANNEL_OCCUPIED  :: u32(0x02)

OK                 :: Status(0x00000)
ERROR_XMTFULL      :: Status(0x00001)
ERROR_OVERRUN      :: Status(0x00002)
ERROR_BUSLIGHT     :: Status(0x00004)
ERROR_BUSHEAVY     :: Status(0x00008)
ERROR_BUSOFF       :: Status(0x00010)
ERROR_BUSPASSIVE   :: Status(0x40000)
ERROR_ANYBUSERR    :: Status(0x4001C)
ERROR_QRCVEMPTY    :: Status(0x00020)
ERROR_QOVERRUN     :: Status(0x00040)
ERROR_QXMTFULL     :: Status(0x00080)
ERROR_REGTEST      :: Status(0x00100)
ERROR_NODRIVER     :: Status(0x00200)
ERROR_HWINUSE      :: Status(0x00400)
ERROR_NETINUSE     :: Status(0x00800)
ERROR_ILLHW        :: Status(0x01400)
ERROR_ILLNET       :: Status(0x01800)
ERROR_ILLCLIENT    :: Status(0x01C00)
ERROR_RESOURCE     :: Status(0x02000)
ERROR_ILLPARAMTYPE :: Status(0x04000)
ERROR_ILLPARAMVAL  :: Status(0x08000)
ERROR_UNKNOWN      :: Status(0x10000)
ERROR_ILLDATA      :: Status(0x20000)
ERROR_ILLMODE      :: Status(0x80000)
ERROR_CAUTION      :: Status(0x2000000)
ERROR_INITIALIZE   :: Status(0x4000000)
ERROR_ILLOPERATION :: Status(0x8000000)

BAUD_1M   :: Baudrate(0x0014)
BAUD_800K :: Baudrate(0x0016)
BAUD_500K :: Baudrate(0x001C)
BAUD_250K :: Baudrate(0x011C)
BAUD_125K :: Baudrate(0x031C)
BAUD_100K :: Baudrate(0x432F)
BAUD_95K  :: Baudrate(0xC34E)
BAUD_83K  :: Baudrate(0x852B)
BAUD_50K  :: Baudrate(0x472F)
BAUD_47K  :: Baudrate(0x1414)
BAUD_33K  :: Baudrate(0x8B2F)
BAUD_20K  :: Baudrate(0x532F)
BAUD_10K  :: Baudrate(0x672F)
BAUD_5K   :: Baudrate(0x7F7F)


MESSAGE_STANDARD :: Message_Type(0x00)
MESSAGE_RTR      :: Message_Type(0x01)
MESSAGE_EXTENDED :: Message_Type(0x02)
MESSAGE_FD       :: Message_Type(0x04)
MESSAGE_BRS      :: Message_Type(0x08)
MESSAGE_ESI      :: Message_Type(0x10)
MESSAGE_ECHO     :: Message_Type(0x20)
MESSAGE_ERRFRAME :: Message_Type(0x40)
MESSAGE_STATUS   :: Message_Type(0x80)

MODE_STANDARD :: Message_Type(0x00)
MODE_EXTENDED :: Message_Type(0x02)

FILTER_CLOSE  :: u8(0x00)
FILTER_OPEN   :: u8(0x01)
FILTER_CUSTOM :: u8(0x02)

LANGUAGE_NEUTRAL :: u16(0x00)
LANGUAGE_ENGLISH :: u16(0x09)

@(default_calling_convention = "stdcall", link_prefix = "CAN_")
foreign pcan_lib {
	Initialize :: proc(channel: Handle, btr0btr1: Baudrate, deprecated1: u8 = 0, deprecated2: u32 = 0, deprecated3: u16 = 0) -> Status ---
	Uninitialize :: proc(channel: Handle) -> Status ---
	Reset :: proc(channel: Handle) -> Status ---
	GetStatus :: proc(channel: Handle) -> Status ---
	Read :: proc(channel: Handle, msg: ^Msg, timestamp: ^Timestamp) -> Status ---
	Write :: proc(channel: Handle, msg: ^Msg) -> Status ---
	FilterMessages :: proc(channel: Handle, from_id: u32, to_id: u32, mode: Message_Type) -> Status ---
	GetValue :: proc(channel: Handle, param: Parameter, buffer: rawptr, buffer_length: u32) -> Status ---
	SetValue :: proc(channel: Handle, param: Parameter, buffer: rawptr, buffer_length: u32) -> Status ---
	LookUpChannel :: proc(parameters: cstring, found: ^Handle) -> Status ---
	GetErrorText :: proc(error: Status, language: u16, buffer: [^]u8) -> Status ---
}
