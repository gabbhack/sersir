# Sersir examples

[Install Sersir JSON](../docs/start.md#install), save
[github_issue.nim](github_issue.nim) in the project directory and run it.

```sh
nimony c -r github_issue.nim
```

The program reads a saved response and prints the request it would send.

```text
PATCH /repos/octocat/Hello-World/issues/42
{"title":"[Docs] Fix search"}
```

## Try another program

Download one file and run it the same way. Use `nimony n -r` for native code.

| File | What to try |
|---|---|
| [issue_cache.nim](issue_cache.nim) | [Cache an issue](../docs/start.md#try-the-cache) as MessagePack and read it back as JSON. Install both adapters. |
| [github_issue.nim](github_issue.nim) | Read the issue number and prepare a title update |
| [orders.nim](orders.nim) | Accept an old key, supply a missing quantity and validate a line item |
| [retry_policy.nim](retry_policy.nim) | Convert whole seconds to milliseconds and prevent lossy writes |
| [legacy_flag.nim](legacy_flag.nim) | Encode one boolean as `"Y"` or `"N"` with a field codec |
| [booking.nim](booking.nim) | [Write a codec](../docs/codecs.md) for a time interval in a booking request |
| [words.nim](words.nim) | [Build a reader and writer](../docs/adapters.md) for a text format using only the core library |
