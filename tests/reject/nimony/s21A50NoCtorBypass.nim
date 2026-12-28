# id: s21A50NoCtorBypass
# mode: check
# category: nimony
# expect: undeclared field: 'cache' for type WithPrivateSkip
import flattenowner
discard WithPrivateSkip(label: "x", cache: 1)
