## Mutate the same model in each format under finite read budgets.
import std/assertions
import sersir, sersir/binary, sersir_json, sersir_msgpack, sersir_postcard, mutations, checkcalls

type Packet {.serde.} = object
  active: bool
  label: string
  values: seq[int]

let packet = Packet(active: true, label: "λ", values: @[1, -2, 300])
let json = must(toJson(packet))
var text: seq[byte] = @[]
for c in json: text.add byte(c)
let msg = must(toMsgPack(packet))
let post = must(toPostcard(packet))

template exercise(valid, read: untyped) {.untyped.} =
  block:
    let original = must(read(valid, Packet, UntrustedDecodeLimits))
    assert original.active and original.label == packet.label and original.values == packet.values
    for input in mutations(valid):
      try:
        discard read(input, Packet, UntrustedDecodeLimits)
      except SerdeFailure as failure:
        assert diagnostic(failure).message.len > 0

template readJson(input, model, limits: untyped): untyped =
  fromJson(input.chars, model, limits)

exercise(text, readJson)
exercise(msg, fromMsgPack)
exercise(post, fromPostcard)
