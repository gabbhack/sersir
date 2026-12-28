import std/[assertions, syncio]
import sersir, sersir_json

type
  Issue {.deserialize.} = object
    number: int
    title: string
  Update {.serialize.} = object
    title: string

let reply = """{"number":42,"title":"Fix search","state":"open"}"""
try:
  let issue = fromJson(reply, Issue)
  let body = toJson(Update(title: "[Docs] " & issue.title))
  assert body == """{"title":"[Docs] Fix search"}"""
  echo "PATCH /repos/octocat/Hello-World/issues/", issue.number
  echo body
except SerdeFailure as failure:
  let err = diagnostic(failure)
  panic err.path & ": " & err.message
