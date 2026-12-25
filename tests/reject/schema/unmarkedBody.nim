# id: unmarkedBody
# mode: check
# category: schema
# expect: sersir: missing serialize registration for Data
import sersir/plugin/markers
type Data = object
  id*: int
var adapter: int
var obj: Data
ssWriteBody((Data, ), "", CodecSite[Data], (adapter, obj), (int, ))
