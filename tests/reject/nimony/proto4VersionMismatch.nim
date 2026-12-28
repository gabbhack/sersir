# id: proto4VersionMismatch
# mode: check
# category: nimony
# expect: incompatible adapter protocol
import sersir/protocol
const AdapterProtocol = 99
when SersirProtocolVersion != AdapterProtocol:
  {.error: "incompatible adapter protocol".}
