# id: s23SelectiveUnexportedWith
# mode: check
# category: schema
# expect: sersir: cannot resolve with(UnixSeconds) on UnexportedWithEvent.at; export the handler from the model module
import sersir, packed
from s23selunexp import UnexportedWithEvent, makeUnexportedWithEvent
type UnixSeconds* = object
var w: PackedWriter
discard encode(w, makeUnexportedWithEvent())
