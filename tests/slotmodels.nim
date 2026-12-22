# The model owner does not overload default(bool). Only the decoder client does.
import sersir

type
  Wide* {.serde.} = object
    a*, b*, c*, d*, e*, f*, g*, h*, i*, j*, k*, l*, m*, n*, o*, p*: int
  WithDefaults* {.serde(defaultValue(77)).} = object
    a*, b*, c*, d*, e*, f*, g*, h*, i*, j*, k*, l*, m*, n*, o*: int
    p* {.defaultValue: 91.}: int
