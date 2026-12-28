# id: s23QualifiedWrongModule
# mode: check
# category: schema
# expect: sersir: cannot resolve s23unix.ReexpCodec in with on WrongQualifier.x
import sersir, packed
from s23selowner import WrongQualifier
var w: PackedWriter
discard encode(w, WrongQualifier(x: 1))
