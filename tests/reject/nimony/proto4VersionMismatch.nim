# id: proto4VersionMismatch
# mode: check
# category: nimony
# expect: requires Sersir Protocol 3
import sersir/protocol
when SersirProtocolVersion != 3:
  {.error: "requires Sersir Protocol 3".}
