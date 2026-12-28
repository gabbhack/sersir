# id: s23QualifiedUnexportedWith
# mode: check
# category: schema
# expect: sersir: cannot resolve s23unix.UnixSeconds in with on UnexportedQualified.at
import sersir, packed, s23unix
from s23selunexp import UnexportedQualified
var w: PackedWriter
discard encode(w, UnexportedQualified())
