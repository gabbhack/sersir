import sersir/core
import std/assertions
from named import script

when declared(ssForwarder) or declared(serde):
  {.error: "generator symbol in the core import".}

var d = script(@[], @[7], @["ID"])
try:
  assert codecs.deserialize(d, string) == "ID"
  assert numbers.deserialize(d, int) == 7
except SerdeFailure as failure:
  panic diagnostic(failure).message
