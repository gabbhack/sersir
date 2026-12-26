# id: s21A50NoCtorBypass
# mode: check
# category: nimony
# expect: undeclared field
import flattenowner
discard WithPrivateSkip(label: "x", cache: 1)
