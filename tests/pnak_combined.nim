## Compile a client of all three adapters using only Pnak dependencies.
## Installs sersir_json, sersir_msgpack, and sersir_postcard together against
## ONE resolved sersir core (Protocol 4) and decodes/encodes one shared model
## from independent wire vectors in all three formats.
import std/[assertions, syncio]
import sersir
import sersir_json
import sersir_msgpack
import sersir_postcard

when SersirProtocolVersion != 4:
  {.error: "Expected Sersir Protocol 4 in combined Pnak install".}

type
  Packet {.serde.} = object
    id: int
    ok: bool
    label: string

# Independent wire vectors for Packet(id: 42, ok: true, label: "hi")
let jsonWire = """{"id":42,"ok":true,"label":"hi"}"""
let mpWire = @[
  0x83'u8,
  0xa2, byte('i'), byte('d'), 42,
  0xa2, byte('o'), byte('k'), 0xc3,
  0xa5, byte('l'), byte('a'), byte('b'), byte('e'), byte('l'), 0xa2, byte('h'), byte('i')
]
# Postcard: width=3, zigzag(42) = 84 (0x54), true = 0x01, len("hi") = 2, 'h', 'i'
let pcWire = @[3'u8, 84, 1, 2, byte('h'), byte('i')]

proc run() {.raises: SerdeFailure.} =
  let fromJ = fromJson(jsonWire, Packet)
  let fromM = fromMsgPack(mpWire, Packet)
  let fromP = fromPostcard(pcWire, Packet)

  assert fromJ.id == 42 and fromJ.ok and fromJ.label == "hi"
  assert fromM == fromJ
  assert fromP == fromJ

  assert toJson(fromP) == jsonWire
  assert toMsgPack(fromJ) == mpWire
  assert toPostcard(fromM) == pcWire

try: run()
except SerdeFailure as failure: panic diagnostic(failure).message
echo "combined-3-adapters OK (protocol=", SersirProtocolVersion, ")"
