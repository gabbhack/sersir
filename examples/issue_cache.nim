import std/[opt, syncio]
import sersir, sersir_json, sersir_msgpack

type Ticket {.serde(renameAll(SnakeCase)).} = object
  issueNumber {.aliases("number").}: int
  title: string
  queue {.defaultValue: "triage".}: string
  closedAt {.omitNone.}: Opt[string]

let reply = """{
  "number": 42, "title": "Dark mode",
  "state": "open", "closed_at": null
}"""
try:
  let ticket = fromJson(reply, Ticket)
  let cached = toMsgPack(ticket)
  echo toJson(fromMsgPack(cached, Ticket))
except SerdeFailure as failure:
  echo diagnostic(failure).message
