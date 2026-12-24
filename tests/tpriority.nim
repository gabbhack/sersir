## Model-local hooks shadow system overloads. The caller cannot influence a default.
import checkcalls, sersir, named, std/assertions
from rankowner import Competing, Wrapped, Unsupported
var input = script(@[], @[])
assert must(decode(input, Competing)).ambiguous == 84
assert must(decode(input, Wrapped)).value == 84
assert must(decode(input, Unsupported)).value == 75
