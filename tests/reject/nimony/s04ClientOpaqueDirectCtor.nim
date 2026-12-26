# id: s04ClientOpaqueDirectCtor
# mode: check
# category: nimony
# expect: undeclared field: 'secret' for type OpaquePrivate
import s04bridge
discard OpaquePrivate(number: 1, secret: 2)
