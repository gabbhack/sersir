# id: pairTwoVia
# mode: check
# category: schema
# expect: sersir: duplicate pragma via on Row
import sersir, packed
type Row {.serde(via(int), via(string)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
