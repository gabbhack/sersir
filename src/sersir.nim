## Define a model in Nimony and let a format adapter read and write it.
## Import `sersir` both where you define the model and where you use it.
## The model module needs no format imports.
##
## ```nim
## import sersir
##
## type User {.serde(renameAll(SnakeCase), denyUnknownFields, skipPrivate).} = object
##   firstName* {.aliases("name", SnakeCase).}: string
##   token: string
## ```
##
## In named formats this writes `first_name`, accepts `firstName`, `name`
## and `first_name`, rejects unknown keys and never writes `token`.
##
## | Need | On the type | After declaration or import |
## |---|---|---|
## | Read and write | `{.serde.}` | `deriveSerde(User)` |
## | Write only | `{.serialize.}` | `deriveSerialize(User)` |
## | Read only | `{.deserialize.}` | `deriveDeserialize(User)` |
##
## Choose one form per direction. The compiler checks the schema when the
## codec is first instantiated for an adapter. Test each direction you use.
##
## - [Model annotations](sersir/plugin/markers.html) and [explicit registration](sersir/derive.html)
## - [Message boundaries](sersir/core.html) and [error paths](sersir/errors.html)
## - [Standard codecs](sersir/codecs.html), [numbers](sersir/numbers.html) and [borrowing](sersir/borrow.html)
## - [Adapter protocol and decode limits](sersir/protocol.html)
##
## Import `sersir/maps` for tables, `sersir/series` for incremental sequences
## and `sersir/conformance` in adapter tests. See the [symbol index](theindex.html).
import sersir/derive
export derive except ssWriteFlag, ssReadFlag
