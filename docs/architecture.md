# Architecture

Follow `Park` down the left column to write JSON or up the right to read it.
Select a layer to see how it works.

<nav class="flow" aria-label="Two directions through Sersir" markdown="1">
<strong>↓ Serialize</strong>
<strong>Deserialize ↑</strong>
<div markdown="1">

[Model](#model)

```nimrod
Route(name: "B12", stops: @["Park"])
```

</div>
<div markdown="1">

[↓ Codec](#codec)

```nimrod
serialize(w, route.stops[0])
```

</div>
<div markdown="1">

[↑ Codec](#codec)

```nimrod
deserialize(r, string)
```

</div>
<div markdown="1">

[↓ Protocol](#protocol)

```nimrod
w.writeString("Park")
```

</div>
<div markdown="1">

[↑ Protocol](#protocol)

```nimrod
r.readString()
```

</div>
<div markdown="1">

[↓ Adapter](#adapter)

```nimrod
w: var JsonWriter[string]
```

</div>
<div markdown="1">

[↑ Adapter](#adapter)

```nimrod
r: var ViewReader
```

</div>
<div markdown="1">

[Document](#document)

```json
{"name":"B12","stops":["Park"]}
```

</div>
</nav>

## Model

The fields of `Route` describe the data. Import the JSON adapter at
the point where the program exchanges a document.

```nim
import std/syncio
import sersir, sersir_json

type Route {.serde.} = object
  name: string
  stops: seq[string]

try:
  let route = Route(name: "B12", stops: @["Park"])
  let text = toJson(route)
  echo fromJson(text, Route).stops[0]
except SerdeFailure as failure:
  echo diagnostic(failure).message
```

Output: `Park`

[Install Sersir JSON](start.md#install) · [Choose fields and types](models.md) · [↑ Map](#architecture)

## Codec

`{.serde.}` generates a codec for `Route`. At `stops` it calls the
sequence codec, which visits each item with the string codec. A custom
stop type would replace just that last step.

[Write a codec for one type](codecs.md#2-define-a-pair-of-overloads) · [↑ Map](#architecture)

## Protocol

Codecs call operations on a writer (`w`) or a reader (`r`). The
sequence writer knows the length up front. A JSON reader discovers it
as it reaches the closing bracket.

| Step | Write | Read |
| --- | --- | --- |
| Open the list | `w.beginSeq(1)` | `count = r.openSeq()` returns `UnknownCount()` |
| Visit `i = ElementPosition(0)` | `w.writeElement(i)` | `r.nextElement(i, count)` returns `true` |
| Finish the list | `w.endSeq()` | `r.closeSeq()` after `nextElement` returns `false` |

[Implement the protocol](design.md#implement-an-adapter) · [↑ Map](#architecture)

## Adapter

The map shows the types inside the JSON adapter. `toJson` creates a
`JsonWriter[string]` to quote and escape text. `fromJson` creates a
private `ViewReader` to decode it. Your model only needs the public
functions. Both spellings below produce the same stop name.

```nim
import std/syncio
import sersir, sersir_json

try:
  let stops = fromJson("""["Park", "\u0050ark"]""", seq[string])
  echo stops[0] == stops[1]
except SerdeFailure as failure:
  echo diagnostic(failure).message
```

Output: `true`

[Build a reader and writer for another format](adapters.md) · [↑ Map](#architecture)

## Document

`toJson` calls `finishWrite` after the root value. `fromJson` calls
`finishRead` to reject trailing input. A nested codec leaves the
next token for its parent. In the route example, try changing the
last line of the `try` block to this one.

```nimrod
echo fromJson(text & " []", Route).name
```

The second value triggers `trailingData`.

[Handle a failed read](limits.md) · [↑ Map](#architecture)
